"""Deterministic research parser for the event model of FMOD Studio 1.x banks (S1: API 1.06.02,
bank FMT FileVersion 0x3F / CompatVersion 0x3B). Research only; plan "2g" ports the result to Dart.

Every metadata chunk is decoded field by field and must be consumed exactly (R.done(); element
lists also check each element against its declared size). Not decoded: the body of `SND ` (sample
data; only the FSB5 header, sample headers and name table are read, located through `SNDH`), and
`LWAV` (S2 only, never present). Empty (size-0) SNDH/STDT/STBL, and empty TRTL from 0x44, are
recorded as empty. There is no scanning: the RIFF tree gives every chunk, every LIST collection
starts with an LCNT that must match its item count, and every list inside a chunk carries its count.

Field layouts follow FModBankParser @b7cfcfc (Apache-2.0, read as reference only; file/line
citations are in the research note) with its version gates. They are verified byte-exact on all 30
S1 banks (0x3F) and on S2 (0x58) 204.bank + Master Bank; gates for versions not seen raise.
Semantics (what each GUID points at, units, kinds) are verified by the check() calls in Resolver
and bank_checks(); see the research note for which facts are proven and which are inferred.

Usage:
  python3 -I fev_events.py [--strings <Master Bank.strings.bank>] [--out DIR] [--tree] <bank> [...]
    --out DIR   write <DIR>/<bank>.events.json (event model) and <DIR>/<bank>.summary.json
                (counts, checks, observations) per bank; keep DIR outside the repo
    --tree      print the child-chunk sequence of each LIST type
    Load the Master Bank alongside a content bank to check event input-bus routing into the mixer.
  python3 -I fev_events.py --summarize DIR [--strings <Master Bank.strings.bank>]
    aggregate the *.summary.json files of a sweep and cross-check event GUIDs against the strings
"""
import json
import os
import struct
import sys
from collections import Counter, OrderedDict, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import stdt_layout  # noqa: E402  (strings-bank parser, same directory)

ZERO = '{00000000-0000-0000-0000-000000000000}'


# ---------------------------------------------------------------------------------------------
# Primitive reader with exact-consumption accounting
# ---------------------------------------------------------------------------------------------

class R:
    """Reads one chunk body; done() asserts the body was consumed exactly."""

    def __init__(self, b, what, ver):
        self.b, self.o, self.what, self.ver = b, 0, what, ver

    def _take(self, n):
        if self.o + n > len(self.b):
            raise ValueError('%s: read of %d at %d overruns %d-byte body' % (self.what, n, self.o, len(self.b)))
        s = self.b[self.o:self.o + n]
        self.o += n
        return s

    def u8(self):
        return self._take(1)[0]

    def b8(self):
        v = self.u8()
        assert v in (0, 1), '%s: bool byte %d at %d' % (self.what, v, self.o - 1)
        return bool(v)

    def u16(self):
        return struct.unpack('<H', self._take(2))[0]

    def i16(self):
        return struct.unpack('<h', self._take(2))[0]

    def u32(self):
        return struct.unpack('<I', self._take(4))[0]

    def i32(self):
        return struct.unpack('<i', self._take(4))[0]

    def i64(self):
        return struct.unpack('<q', self._take(8))[0]

    def f32(self):
        return struct.unpack('<f', self._take(4))[0]

    def guid(self):
        return guid_str(self._take(16))

    def x16(self):
        v = self.u16()
        if v & 0x8000:
            v = (v & 0x7FFF) | (self.u16() << 15)
        return v

    def string(self):
        n = self.x16()
        return self._take(n).decode('utf-8')

    def elist(self, fn, esize=None):
        """Fixed-size element list: X16 (count<<1)|1, then (if count) u16 elementSize, elements."""
        raw = self.x16()
        assert raw & 1 == 1, '%s: fixed list header %#x has flag bit 0 at %d' % (self.what, raw, self.o)
        n = raw >> 1
        if n == 0:
            return []
        es = self.u16()
        if esize is not None:
            assert es == esize, '%s: element size %d != expected %d' % (self.what, es, esize)
        out = []
        for _ in range(n):
            s = self.o
            out.append(fn(self))
            assert self.o - s == es, '%s: element consumed %d != size %d' % (self.what, self.o - s, es)
        return out

    def vlist(self, fn):
        """Versioned element list: X16 (count<<1)|0, then per element u16 size + element."""
        raw = self.x16()
        assert raw & 1 == 0, '%s: versioned list header %#x has flag bit 1' % (self.what, raw)
        out = []
        for _ in range(raw >> 1):
            es = self.u16()
            s = self.o
            out.append(fn(self))
            assert self.o - s == es, '%s: versioned element consumed %d != size %d' % (self.what, self.o - s, es)
        return out

    def sized(self, fn):
        """u16 payload size, then a struct that must consume exactly that many bytes."""
        es = self.u16()
        s = self.o
        v = fn(self)
        assert self.o - s == es, '%s: sized struct consumed %d != %d' % (self.what, self.o - s, es)
        return v

    def done(self):
        assert self.o == len(self.b), '%s: consumed %d of %d bytes' % (self.what, self.o, len(self.b))


def guid_str(g):
    d1, d2, d3 = struct.unpack('<IHH', g[:8])
    return '{%08x-%04x-%04x-%s-%s}' % (d1, d2, d3, g[8:10].hex(), g[10:16].hex())


# ---------------------------------------------------------------------------------------------
# Shared sub-structures
# ---------------------------------------------------------------------------------------------

def rd_guid(r):
    return r.guid()


def rd_routable(r):
    # FRoutable: u16 size, GUID output, u32 output channel layout, u32 channel mask
    return r.sized(lambda r: OrderedDict(output=r.guid(), channel_layout=r.u32(), channel_mask=r.u32()))


def rd_quantization(r):
    unit = r.u32()
    assert unit <= 2, 'quantization unit %d' % unit   # 0 none, 1 bar, 2 eighth note (all carry a multiplier)
    return OrderedDict(unit=unit, multiplier=r.i32())


def rd_mixer_strip(r):
    return r.sized(lambda r: OrderedDict(volume=r.f32(), pitch=r.f32()))


def rd_trigger_box(r):
    return OrderedDict(instrument=r.guid(), start=r.u32(), length=r.u32())


def rd_legacy_param_box(r):
    return OrderedDict(instrument=r.guid(), start=r.f32(), length=r.f32())


def rd_named_marker(r):
    return OrderedDict(guid=r.guid(), position=r.u32(), name=r.string())


def rd_tempo_marker(r):
    return OrderedDict(guid=r.guid(), time_signature=r.i64(), position=r.u32(), tempo=r.f32())


def rd_user_float(r):
    return OrderedDict(name=r.string(), value=r.f32())


def rd_user_string(r):
    return OrderedDict(key=r.string(), value=r.string())


def rd_playlist_entry(r):
    return OrderedDict(instrument=r.guid(), weight=r.f32())


def rd_param_stub(r):
    return OrderedDict(stub_index=r.u32(), parameter=r.guid(), initial_value=r.f32())


def rd_curve_point(r):
    # X is an f32 parameter value, or (controller input = timeline) a u32 sample position stored
    # in the same 4 bytes; keep both readings and let resolve() pick by the controller's input.
    xb = r.u32()
    return OrderedDict(x=struct.unpack('<f', struct.pack('<I', xb))[0], x_u32=xb, y=r.f32(),
                       shape=r.f32(), type=r.u32())


def rd_mapping_point(r):
    return OrderedDict(x=r.f32(), y=r.f32())


def rd_fade_curve(r):
    return OrderedDict(bus=r.guid(), curve=r.guid())


def rd_controller_override(r):
    return OrderedDict(controller=r.guid(), curve=r.guid())


def rd_legacy_condition(r):
    return OrderedDict(parameter=r.guid(), minimum=r.f32(), maximum=r.f32())


def rd_effect_param(r):
    t = r.i32()
    if t in (0, 1):
        return OrderedDict(type=t, value=r.f32())
    if t == 2:
        return OrderedDict(type=t, value=r.b8())
    if t == 3:
        n = r.x16()
        return OrderedDict(type=t, data=r._take(n).hex())
    raise ValueError('effect parameter type %d' % t)


# ---------------------------------------------------------------------------------------------
# Chunk body decoders (FileVersion 0x3F). Each returns an OrderedDict and must consume the body.
# ---------------------------------------------------------------------------------------------

def d_FMT(r):
    return OrderedDict(file_version=r.u32(), compat_version=r.u32())


def d_BNKI(r):
    d = OrderedDict(guid=r.guid(), hash=r.u32() | (r.u32() << 32))      # >=0x37: u64 hash
    if r.ver >= 0x41:
        d['top_level_event_count'] = r.i32()
    if r.ver >= 0x4D:
        d['export_flags'] = r.i32()
    return d


def d_LCNT(r):
    return r.u32()


def d_SNDH(r):
    # element list of {u32 fsbOffset, u32 fsbSize} (absolute file offset)
    return r.elist(lambda r: OrderedDict(offset=r.u32(), size=r.u32()), 8)


def d_bus_head(r, routable=True):
    d = OrderedDict(guid=r.guid())
    if routable:
        d['routable'] = rd_routable(r)
    return d


def d_IBSB(r):
    return d_bus_head(r)


def d_GBSB(r):
    return d_bus_head(r)


def d_RBSB(r):
    return d_bus_head(r)


def d_MBSB(r):
    return d_bus_head(r, routable=r.ver >= 0x49)      # master bus is routable only from 0x49


def d_BUS(r):
    d = OrderedDict(flags=r.u8())               # u8 before 0x8C
    d['input_channel_layout'] = r.u32()
    d['prefader_effects'] = r.elist(rd_guid, 16)
    d['postfader_effects'] = r.elist(rd_guid, 16)
    d['mixer_strip'] = rd_mixer_strip(r)
    if r.ver >= 0x42:
        d['max_polyphony'] = r.i32()
        d['polyphony_limit_behavior'] = r.i32()
    assert r.ver < 0x5B, 'BUS: gates >= 0x5B not implemented'
    return d


def d_BEFB(r):
    assert 0x3D <= r.ver < 0x5B, 'BEFB gates outside 0x3D..0x5A not implemented'
    return OrderedDict(guid=r.guid(), input_channel_layout=r.u32(), dsp_type=r.u32(), bypass=r.b8())


def d_PEFB(r):
    return OrderedDict(guid=r.guid(), input_channel_layout=r.u32(), plugin=r.string(), name=r.string(),
                       bypass=r.b8())


def d_PMEF(r):
    n = r.i32()
    assert r.ver < 0x6E, 'PMEF sidechain flag (>= 0x6E) not implemented'
    return OrderedDict(parameters=[rd_effect_param(r) for _ in range(n)])


def d_SEFB(r):
    return OrderedDict(guid=r.guid(), input_channel_layout=r.u32(), return_bus=r.guid(), level=r.f32(),
                       bypass=r.b8())


def d_EVTB(r):
    assert r.ver >= 0x3C        # below 0x3C a dummy element list follows parameter_layouts
    d = OrderedDict(guid=r.guid(), snapshot=r.guid(), timeline=r.guid(), input_bus=r.guid(),
                    master_track=r.guid())
    d['max_polyphony'] = r.i32()
    d['priority'] = r.i32()
    d['legacy_u8'] = r.u8()                      # FBP reads a bool here, then overwrites it (>=0x34)
    d['scheduling_mode'] = r.i32()
    d['parameter_layouts'] = r.elist(rd_guid, 16)
    d['user_floats'] = r.vlist(rd_user_float)
    d['user_strings'] = r.vlist(rd_user_string)
    d['doppler_scale'] = r.f32()                 # >=0x30
    d['polyphony_limit_behavior'] = r.i32()      # >=0x34
    if r.ver >= 0x4E:
        d['trigger_cooldown'] = r.f32()
    assert r.ver < 0x61, 'EVTB gates >= 0x61 not implemented'
    return d


def d_TLNB(r):
    assert r.ver < 0x6D and r.ver < 0x84
    d = OrderedDict(guid=r.guid(), legacy_parent=r.guid())    # <0x6D: extra GUID
    d['trigger_boxes'] = r.elist(rd_trigger_box, 24)
    d['timelocked_trigger_boxes'] = r.elist(rd_trigger_box, 24)
    d['legacy_u32s'] = r.elist(lambda r: r.u32(), 4)           # <0x84 (sustain points later)
    d['named_markers'] = r.vlist(rd_named_marker)
    d['tempo_markers'] = r.elist(rd_tempo_marker, 32)
    return d


def d_CTRO(r):
    return r.elist(rd_guid, 16)


def d_TRNB(r):
    d = OrderedDict(guid=r.guid(), destination=r.guid(), start=r.u32(), end=r.u32())
    if r.ver < 0x43:
        d['condition'] = rd_legacy_condition(r)  # <0x43: one inline condition
    else:                                        # 0x43..0x81: a list of conditions
        assert r.ver < 0x82
        d['conditions'] = r.elist(rd_legacy_condition, 24)
    d['quantization'] = rd_quantization(r)
    d['chance_percent'] = r.f32()
    d['flags'] = r.u32()
    d['legacy_bool_38'] = r.b8()                 # >=0x38 && <0x7F
    assert r.ver < 0x67, 'TRNB gates >= 0x67 not implemented'
    return d


def d_TRTL(r):
    assert 0x3E <= r.ver < 0x7E
    d = OrderedDict(length=r.u32())
    d['first_list'] = r.elist(rd_controller_override, 32)   # FBP: FadeOverrides
    d['timelocked_trigger_boxes'] = r.elist(rd_trigger_box, 24)
    d['triggered_trigger_boxes'] = r.elist(rd_trigger_box, 24)
    d['lead_in'] = r.u32()                        # >=0x3E
    d['lead_out'] = r.u32()
    d['lead_in_curves'] = r.elist(rd_fade_curve, 32)
    d['lead_out_curves'] = r.elist(rd_fade_curve, 32)
    d['curve_mapping'] = r.guid()
    return d


def d_PMLB(r):
    d = OrderedDict(guid=r.guid(), parameter=r.guid(), legacy_parent=r.guid())   # <0x6D: extra GUID
    d['trigger_boxes'] = r.elist(rd_legacy_param_box, 24)                      # <0x6A legacy form
    return d


def d_PRMB(r):
    d = OrderedDict(guid=r.guid())
    d['legacy_bool_a'] = r.b8()                   # <0x70
    d['type'] = r.u32()
    d['name'] = r.string()
    d['minimum'] = r.f32()
    d['maximum'] = r.f32()
    d['default'] = r.f32()
    d['velocity'] = r.f32()
    d['seek_speed'] = r.f32()                     # <0x8F
    d['legacy_bool_b'] = r.b8()                   # <0x70
    d['legacy_guids'] = r.elist(rd_guid, 16)      # <0x60
    if r.ver > 0x52:
        d['seek_speed_down'] = r.f32()            # 0x53..0x8E
        d['legacy_bool_c'] = r.b8()               # 0x53..0x6F
    assert r.ver < 0x60
    return d


def d_CTRL(r):
    return OrderedDict(guid=r.guid(), property_owner=r.guid(), legacy_input=r.guid(),  # <0x5A input
                       curve=r.guid(), property_index=r.i32())


def d_CURV(r):
    return OrderedDict(guid=r.guid(), owner=r.guid(), points=r.elist(rd_curve_point, 16))


def d_MAP(r):
    return OrderedDict(guid=r.guid(), points=r.elist(rd_mapping_point, 8))


def d_PROP(r):
    return OrderedDict(index=r.u32(), method=r.u16(), type=r.u16(), mapping=r.guid(),
                       controllers=r.elist(rd_guid, 16), modulators=r.elist(rd_guid, 16))


def d_MODU(r):
    if r.ver >= 0x55:                             # MODB (LIST(MODU) item) from 0x55
        return d_MODU_55(r)
    d = OrderedDict(guid=r.guid(), owner=r.guid(), property_index=r.i32(), type=r.i32())

    def sub(r):
        t = d['type']
        if t == 0:   # AHDSR
            names = ('initial', 'peak', 'sustain', 'attack', 'hold', 'decay', 'release',
                     'attack_shape', 'decay_shape', 'release_shape')
            return OrderedDict((n, r.f32()) for n in names)
        if t == 1:   # random, <0x55: min/max
            return OrderedDict(minimum=r.f32(), maximum=r.f32())
        if t == 2:   # envelope follower, <0x53: min, max, threshold min/max, effect GUID
            return OrderedDict(minimum=r.f32(), maximum=r.f32(), threshold_min=r.f32(),
                               threshold_max=r.f32(), effect=r.guid())
        if t == 3:   # LFO
            return OrderedDict(shape=r.u32(), flags=r.u32(), rate=r.f32(), amount=r.f32(),
                               phase=r.f32(), direction=r.f32())
        raise ValueError('modulator type %d' % t)
    d['body'] = r.sized(sub)                      # <0x55: u16 size before the subnode
    return d


def d_MODU_55(r):
    # u16 size covers the header only (GUID, owner, property index, type, property type); the
    # type-specific body follows it (checked on S2 204.bank: size 44, then 4 bytes of Random)
    d = r.sized(lambda r: OrderedDict(guid=r.guid(), owner=r.guid(), property_index=r.i32(), type=r.i32(),
                                      property_type=r.i32()))
    assert r.ver < 0x74 and r.ver < 0x90, 'MODB gates >= 0x74 not implemented'
    t = d['type']
    if t == 0:
        names = ('initial', 'peak', 'sustain', 'attack', 'hold', 'decay', 'release',
                 'attack_shape', 'decay_shape', 'release_shape')
        d['body'] = OrderedDict((n, r.f32()) for n in names)
    elif t == 1:
        d['body'] = OrderedDict(amount=r.f32())
    elif t == 2:
        d['body'] = OrderedDict(amount=r.f32(), threshold_min=r.f32(), threshold_max=r.f32(),
                                attack=r.f32(), release=r.f32())
    elif t == 3:
        d['body'] = OrderedDict(shape=r.u32(), flags=r.u32(), rate=r.f32(), amount=r.f32(),
                                phase=r.f32(), direction=r.f32())
    else:
        raise ValueError('modulator type %d' % t)
    return d


def d_INST(r):
    d = OrderedDict(timeline=r.guid(), volume=r.f32(), pitch=r.f32(), loop_count=r.i32())
    d['flags'] = r.u8()                           # u8 before 0x82
    d['offset_3d_distance'] = r.f32()
    d['trigger_chance_percent'] = r.f32()
    d['trigger_delay'] = [r.f32(), r.f32()]
    d['quantization'] = rd_quantization(r)
    d['control_parameter'] = r.guid()
    d['autopitch_reference'] = r.f32()
    d['initial_seek_position'] = r.f32()
    d['max_polyphony'] = r.i32()
    d['routable'] = rd_routable(r)
    d['polyphony_limit_behavior'] = r.i32()       # >=0x35
    if r.ver >= 0x47:
        d['left_trim_offset'] = r.u32()
    if r.ver >= 0x48:
        d['initial_seek_percent'] = r.f32()
    if r.ver >= 0x50:
        d['autopitch_at_minimum'] = r.f32()
    assert r.ver < 0x82
    return d


def d_WAIB(r):
    d = OrderedDict(guid=r.guid())
    if r.ver < 0x46:
        d['legacy_loading_mode'] = r.u32()        # <0x46: loading mode lives here
    d['waveform'] = r.guid()
    return d


def d_MUIB(r):
    return OrderedDict(guid=r.guid())


def d_SPIB(r):
    d = OrderedDict(guid=r.guid(), max_spawn_polyphony=r.i32(), spawn_count=r.i32(),
                    spawn_interval=[r.f32(), r.f32()])
    d['legacy_range'] = [r.f32(), r.f32()]        # <0x68
    d['spawn_polyphony_limit_behavior'] = r.i32() # >=0x39
    if r.ver >= 0x5E:
        d['spawn_rate'] = r.f32()
    assert r.ver < 0x68
    return d


def d_PRIB(r):
    return OrderedDict(guid=r.guid(), name=r.string())


def d_EVIB(r):
    return OrderedDict(guid=r.guid(), event=r.guid(), snapshot_intensity=r.f32(),
                       parameter_stubs=r.elist(rd_param_stub, 24))


def d_SLNB(r):
    return OrderedDict(guid=r.guid(), duration=r.f32())


def d_PLST(r):
    d = OrderedDict(play_mode=r.i32(), selection_mode=r.i32())
    d['entries'] = r.elist(rd_playlist_entry, 20)
    return d


def d_WAV(r):
    d = OrderedDict(guid=r.guid())
    def body(r):
        b = OrderedDict(sound_bank_index=r.i32(), subsound_index=r.i32())
        if r.ver >= 0x46:
            b['loading_mode'] = r.u32()           # >=0x46: loading mode moves here from WAIB
        return b
    d.update(r.sized(body))
    return d


def d_SCEF(r):
    # sidechain effect (bare chunk in LIST(SCFX)): GUID, bool active, GUID targets
    d = OrderedDict(guid=r.guid(), active=r.b8(), targets=r.elist(rd_guid, 16))
    if 0x4A <= r.ver <= 0x5A:
        d['input_channel_layout'] = r.u32()
    if r.ver >= 0x53:
        d['modulators'] = r.elist(rd_guid, 16)
    return d


def d_VCAB(r):
    return OrderedDict(guid=r.guid(), strips=r.elist(rd_guid, 16), mixer_strip=rd_mixer_strip(r))


def d_SNAB(r):
    d = OrderedDict(guid=r.guid(), priority=r.i32())
    # entry = {u32 id, GUID target, u32 property index, f32 value}. FBP FSnapshot.cs reads the GUID
    # first; the return-bus GUID found at entry offset 4 in Master Bank shows the order used here.
    d['entries'] = r.elist(lambda r: OrderedDict(id=r.u32(), target=r.guid(),
                                                  property_index=r.u32(), value=r.f32()), 28)
    d['blending'] = r.b8()
    d['resolution_method'] = r.u32()
    d['intensity'] = r.f32()
    return d


DECODERS = {
    'FMT ': d_FMT, 'BNKI': d_BNKI, 'LCNT': d_LCNT, 'SNDH': d_SNDH,
    'IBSB': d_IBSB, 'GBSB': d_GBSB, 'RBSB': d_RBSB, 'MBSB': d_MBSB, 'BUS ': d_BUS,
    'BEFB': d_BEFB, 'PEFB': d_PEFB, 'PMEF': d_PMEF, 'SEFB': d_SEFB,
    'EVTB': d_EVTB, 'TLNB': d_TLNB, 'CTRO': d_CTRO, 'TRNB': d_TRNB, 'TRTL': d_TRTL,
    'PMLB': d_PMLB, 'PRMB': d_PRMB, 'CTRL': d_CTRL, 'CURV': d_CURV, 'MAP ': d_MAP,
    'PROP': d_PROP, 'MODU': d_MODU, 'INST': d_INST, 'WAIB': d_WAIB, 'MUIB': d_MUIB,
    'SPIB': d_SPIB, 'PRIB': d_PRIB, 'EVIB': d_EVIB, 'SLNB': d_SLNB, 'PLST': d_PLST,
    'WAV ': d_WAV, 'VCA ': d_VCAB, 'VCAB': d_VCAB, 'MODB': d_MODU, 'SNAB': d_SNAB, 'SCEF': d_SCEF,
}
# Not decoded: the body of SND (sample data; only its FSB5 header, sample headers and name table
# are read). STDT/STBL/SNDH are empty (size 0) where unused; a non-empty STDT (strings bank) is
# decoded by stdt_layout.parse_stdt, which asserts exact consumption.


# ---------------------------------------------------------------------------------------------
# RIFF tree
# ---------------------------------------------------------------------------------------------

class Chunk:
    __slots__ = ('id', 'ltype', 'off', 'size', 'kids', 'val')

    def __init__(self, cid, ltype, off, size):
        self.id, self.ltype, self.off, self.size, self.kids, self.val = cid, ltype, off, size, [], None

    @property
    def key(self):
        return 'LIST(%s)' % self.ltype if self.ltype else self.id


def read_tree(f, flen):
    """Seek-based RIFF walk (odd sizes padded to even); returns the RIFF root."""
    f.seek(0)
    h = f.read(12)
    assert h[:4] == b'RIFF' and h[8:12] == b'FEV ', 'not an FMOD Studio bank'
    end = 8 + struct.unpack_from('<I', h, 4)[0]
    assert end == flen, 'RIFF size %d != file size %d' % (end, flen)
    root = Chunk('RIFF', 'FEV ', 0, end - 8)

    def walk(parent, off, end):
        while off < end:
            f.seek(off)
            hd = f.read(12)
            cid = hd[:4].decode('latin1')
            size = struct.unpack_from('<I', hd, 4)[0]
            assert off + 8 + size <= end, 'chunk %s at %#x overruns its parent' % (cid, off)
            if cid == 'LIST':
                c = Chunk('LIST', hd[8:12].decode('latin1'), off, size)
                walk(c, off + 12, off + 8 + size)
            else:
                c = Chunk(cid, None, off, size)
            parent.kids.append(c)
            nxt = off + 8 + size
            if size & 1:
                f.seek(nxt)
                pad = f.read(1)
                assert pad == b'\0', 'non-zero RIFF pad byte after %s at %#x' % (cid, off)
                nxt += 1
            off = nxt
        assert off == end, 'chunk walk ended at %#x, parent ends at %#x' % (off, end)

    walk(root, 12, end)
    return root


# Expected children of each item LIST, exactly and in file order.
ITEM_SCHEMA = {
    'IBUS': ('IBSB', 'BUS ', 'LIST(PRPS)'),
    'GBUS': ('GBSB', 'BUS ', 'LIST(PRPS)'),
    'RBUS': ('RBSB', 'BUS ', 'LIST(PRPS)'),
    'MBUS': ('MBSB', 'BUS ', 'LIST(PRPS)'),
    'BEFF': ('BEFB', 'PMEF', 'LIST(PRPS)'),
    'PEFF': ('PEFB', 'PMEF', 'LIST(PRPS)'),
    'SEFF': ('SEFB', 'LIST(PRPS)'),
    'EVNT': ('EVTB', 'LIST(PRPS)'),
    'TMLN': ('TLNB', 'LIST(TRNS)', 'CTRO'),
    'TRAN': ('TRNB', 'TRTL'),
    'PMLO': ('PMLB', 'CTRO'),
    'PARM': ('PRMB', 'LIST(PRPS)'),
    'MUIT': ('MUIB', 'PLST', 'INST', 'LIST(PRPS)'),
    'SPIT': ('SPIB', 'PLST', 'INST', 'LIST(PRPS)'),
    'PRIT': ('PRIB', 'INST', 'LIST(PRPS)'),
    'EVIT': ('EVIB', 'INST', 'LIST(PRPS)'),
    'WAIT': ('WAIB', 'INST', 'LIST(PRPS)'),
    'SLNI': ('SLNB', 'INST', 'LIST(PRPS)'),
    'VCA ': ('VCAB', 'LIST(PRPS)'),
    'MODU': ('MODB', 'LIST(PRPS)'),       # >= 0x55 (modulator becomes a property owner)
    'SNAP': ('SNAB', 'LIST(PRPS)'),
}
# Collection LISTs: optional LCNT (present iff non-empty), then items (LIST(type) or bare chunks).
COLLECTIONS = {
    'IBSS': 'LIST(IBUS)', 'GBSS': 'LIST(GBUS)', 'RBSS': 'LIST(RBUS)', 'MBSS': 'LIST(MBUS)',
    'BEFX': 'LIST(BEFF)', 'PEFX': 'LIST(PEFF)', 'SEFX': 'LIST(SEFF)', 'SCFX': 'SCEF',
    'VCAS': ('VCA ', 'LIST(VCA )'), 'EVTS': 'LIST(EVNT)', 'TLNS': 'LIST(TMLN)', 'PMLS': 'LIST(PMLO)',
    'PRMS': 'LIST(PARM)', 'CTRS': 'CTRL', 'CRVS': 'CURV', 'MPGS': 'MAP ', 'MUIS': 'LIST(MUIT)',
    'SPIS': 'LIST(SPIT)', 'PRIS': 'LIST(PRIT)', 'EVIS': 'LIST(EVIT)', 'WAIS': 'LIST(WAIT)',
    'EFIS': 'LIST(FEIT)', 'SLNS': 'LIST(SLNI)', 'SNAS': 'LIST(SNAP)', 'WAVS': 'WAV ',
    'MODS': ('MODU', 'LIST(MODU)'), 'TRNS': 'LIST(TRAN)', 'PRPS': 'PROP',
    'LWVS': 'LWAV',     # loose waveforms (>= 0x51): empty in the S2 banks checked; LWAV is not decoded
}


class Bank:
    def __init__(self, path):
        self.path = path
        self.name = os.path.basename(path)
        self.decoded = Counter()      # chunk id -> count decoded exactly
        self.decoded_bytes = Counter()
        self.skipped = Counter()
        self.seq = defaultdict(Counter)   # LIST type -> child key sequence counts
        with open(path, 'rb') as f:
            f.seek(0, 2)
            self.flen = f.tell()
            self.root = read_tree(f, self.flen)
            kids = self.root.kids
            assert [k.key for k in kids][:2] == ['FMT ', 'LIST(PROJ)'], [k.key for k in kids]
            self.fmt = self.decode(f, kids[0], 0)
            self.ver = self.fmt['file_version']
            self.proj = kids[1]
            self.snd = [k for k in kids[2:]]
            assert all(k.id == 'SND ' for k in self.snd), [k.key for k in self.snd]
            self.items = defaultdict(list)    # item LIST type / bare chunk id -> list of decoded dicts
            self.walk_proj(f)
            self.fsbs = self.read_fsbs(f)

    def decode(self, f, c, ver):
        f.seek(c.off + 8)
        body = f.read(c.size)
        r = R(body, '%s %s@%#x' % (self.name, c.id, c.off), ver)
        v = DECODERS[c.id](r)
        r.done()
        self.decoded[c.id] += 1
        self.decoded_bytes[c.id] += c.size
        c.val = v
        return v

    def walk_proj(self, f):
        p = self.proj
        top = [k.key for k in p.kids]
        self.top_order = top
        for c in p.kids:
            if c.id == 'LIST':
                self.collection(f, c)
            elif c.id in DECODERS and c.size:
                v = self.decode(f, c, self.ver)
                self.items[c.id].append(v)
            elif c.id == 'STDT' and c.size:
                f.seek(c.off + 8)
                t = stdt_layout.parse_stdt(f.read(c.size))     # exact, see stdt_layout.py
                strs, _ = stdt_layout.verify(t)
                self.items['STDT'].append(len(strs))
                self.decoded['STDT'] += 1
                self.decoded_bytes['STDT'] += c.size
            elif c.size == 0 and c.id in ('SNDH', 'STDT', 'STBL'):
                self.items[c.id].append(None)     # present but empty (no sounds / no strings)
                self.skipped[c.id + ' (empty)'] += 1
            else:
                raise ValueError('%s: unknown PROJ child %s' % (self.name, c.key))

    def collection(self, f, c):
        """A collection LIST: [LCNT n] then n items. Returns the decoded items."""
        assert c.ltype in COLLECTIONS, '%s: unknown collection LIST(%s)' % (self.name, c.ltype)
        want = COLLECTIONS[c.ltype]
        kids = c.kids
        self.seq['coll:' + c.ltype][tuple(sorted(set(k.key for k in kids)))] += 1
        if not kids:
            return []
        assert kids[0].id == 'LCNT', '%s: LIST(%s) without LCNT' % (self.name, c.ltype)
        n = self.decode(f, kids[0], self.ver)
        items = kids[1:]
        assert len(items) == n, '%s: LIST(%s) LCNT %d != %d items' % (self.name, c.ltype, n, len(items))
        out = []
        for it in items:
            assert it.key in (want if isinstance(want, tuple) else (want,)), '%s: LIST(%s) holds %s, expected %s' % (
                self.name, c.ltype, it.key, want)
            if it.id == 'LIST':
                v = self.item(f, it)
            else:
                v = self.decode(f, it, self.ver)
            out.append(v)
            self.items[it.ltype or it.id].append(v)
        return out

    def item(self, f, c):
        schema = ITEM_SCHEMA.get(c.ltype)
        assert schema, '%s: unknown item LIST(%s)' % (self.name, c.ltype)
        keys = tuple(k.key for k in c.kids)
        self.seq['item:' + c.ltype][keys] += 1
        assert keys == schema, '%s: LIST(%s)@%#x children %s != %s' % (self.name, c.ltype, c.off, keys, schema)
        v = OrderedDict()
        for k in c.kids:
            if k.id == 'LIST':
                v[k.ltype] = self.collection(f, k)
            elif k.id == 'TRTL' and k.size == 0 and self.ver >= 0x44:
                v[k.id] = None      # 0x44 TRANSITIONTIMELINE_SKIP_UNUSED: unused timeline left empty
                self.skipped['TRTL (empty)'] += 1
            else:
                v[k.id] = self.decode(f, k, self.ver)
        return v

    def read_fsbs(self, f):
        """FSB5 header + sample headers + names of each SND, located through SNDH."""
        sndh = self.items.get('SNDH')
        assert sndh and len(sndh) == 1, '%s: expected one SNDH' % self.name
        heads = sndh[0] or []
        assert len(heads) == len(self.snd), '%s: SNDH lists %d FSBs, %d SND chunks' % (
            self.name, len(heads), len(self.snd))
        out = []
        for h, snd in zip(heads, self.snd):
            # the FSB lies inside the SND body (after alignment padding) and ends with it
            assert snd.off + 8 <= h['offset'] and h['offset'] + h['size'] == snd.off + 8 + snd.size, (
                '%s: SNDH %s vs SND @%#x+%d' % (self.name, h, snd.off, snd.size))
            f.seek(snd.off + 8)
            pad = f.read(h['offset'] - snd.off - 8)
            assert pad == b'\0' * len(pad), '%s: non-zero SND alignment padding' % self.name
            out.append(read_fsb5(f, h['offset'], h['size']))
            self.skipped['SND '] += 1
        return out


CHANS = [1, 2, 6, 8]
RATES = [4000, 8000, 11000, 11025, 16000, 22050, 24000, 32000, 44100, 48000, 96000]


def read_fsb5(f, base, size):
    f.seek(base)
    h = f.read(0x3C)
    assert h[:4] == b'FSB5', 'no FSB5 at %#x' % base
    ver, n, shs, nts, dsz, codec = struct.unpack_from('<6I', h, 4)
    assert ver == 1
    assert 0x3C + shs + nts + dsz == size, 'FSB5 size %d != header sum' % size
    sh = f.read(shs)
    nt = f.read(nts)
    samples = []
    p = 0
    for i in range(n):
        mode = struct.unpack_from('<Q', sh, p)[0]
        p += 8
        s = OrderedDict(index=i, frames=(mode >> 34) & 0x3FFFFFFF, rate=RATES[(mode >> 1) & 0xF],
                        channels=CHANS[(mode >> 5) & 3])
        more = mode & 1
        while more:
            ef = struct.unpack_from('<I', sh, p)[0]
            more, csz, typ = ef & 1, (ef >> 1) & 0xFFFFFF, (ef >> 25) & 0x7F
            pl = sh[p + 4:p + 4 + csz]
            if typ == 1:
                s['channels'] = pl[0]
            elif typ == 2:
                s['rate'] = struct.unpack_from('<I', pl)[0]
            elif typ == 3:
                s['loop'] = list(struct.unpack_from('<II', pl))
            p += 4 + csz
        samples.append(s)
    assert p == shs, 'FSB5 sample headers consumed %d of %d' % (p, shs)
    if nts:
        for i, s in enumerate(samples):
            o = struct.unpack_from('<I', nt, 4 * i)[0]
            s['name'] = nt[o:nt.index(b'\0', o)].decode('utf-8')
    return OrderedDict(offset=base, codec=codec, count=n, samples=samples)


# ---------------------------------------------------------------------------------------------
# Event model: indexes, resolution, cross-checks
# ---------------------------------------------------------------------------------------------

INSTRUMENTS = OrderedDict([   # item LIST type -> (body chunk, kind)
    ('WAIT', ('WAIB', 'single')), ('MUIT', ('MUIB', 'multi')), ('SPIT', ('SPIB', 'scatterer')),
    ('PRIT', ('PRIB', 'programmer')), ('EVIT', ('EVIB', 'event')), ('SLNI', ('SLNB', 'silence')),
])
BODIES = dict([(k, v[0]) for k, v in INSTRUMENTS.items()] + [
    ('IBUS', 'IBSB'), ('GBUS', 'GBSB'), ('RBUS', 'RBSB'), ('MBUS', 'MBSB'), ('BEFF', 'BEFB'),
    ('PEFF', 'PEFB'), ('SEFF', 'SEFB'), ('EVNT', 'EVTB'), ('TMLN', 'TLNB'), ('PMLO', 'PMLB'),
    ('PARM', 'PRMB'), ('SNAP', 'SNAB'), ('TRAN', 'TRNB')])
BARE = ('CTRL', 'CURV', 'MAP ', 'MODU', 'WAV ', 'VCA ', 'SCEF')
# Property indices (PROP.index / CTRL.property_index / MODU.property_index). [INF] = inferred from
# the owner kind, the PROP mapping curve and the values seen; nothing in the bank names them.
PROPERTY_NAMES = {0: 'volume', 1: 'pitch', 4: 'fade_gain'}
CHECKS = Counter()
OBS = Counter()          # observations (not pass/fail), aggregated by --summarize


def check(cond, what, fails):
    CHECKS[(what, bool(cond))] += 1
    if not cond:
        fails.append(what)


def guid_of(kind, v):
    if kind == 'VCA ' and 'VCAB' in v:     # LIST(VCA ) item form (property owner, from 0x45)
        return v['VCAB']['guid']
    if kind == 'MODU' and 'MODB' in v:     # LIST(MODU) item form (from 0x55)
        return v['MODB']['guid']
    if kind in BODIES:
        return v[BODIES[kind]]['guid']
    return v['guid']


class Index:
    """Per-bank lookup tables by GUID (CTRL/CURV and PMLO/PARM share GUIDs, so one table per kind)."""

    def __init__(self, bank):
        self.bank = bank
        self.by = defaultdict(dict)
        for kind, vs in bank.items.items():
            if kind in BODIES or kind in BARE:
                for v in vs:
                    g = guid_of(kind, v)
                    assert g not in self.by[kind], '%s: duplicate %s %s' % (bank.name, kind, g)
                    self.by[kind][g] = v
        self.inst = {}
        for kind, (body, ikind) in INSTRUMENTS.items():
            for g, v in self.by[kind].items():
                self.inst[g] = (kind, v)
        # PRPS owners: object GUID -> (kind, PROP list)
        self.props = {}
        for kind, table in self.by.items():
            for g, v in table.items():
                if isinstance(v, dict) and 'PRPS' in v:
                    self.props[(kind, g)] = v['PRPS']


class Resolver:
    def __init__(self, banks, strings, fails):
        self.banks, self.strings, self.fails = banks, strings or {}, fails
        self.ix = {b.name: Index(b) for b in banks}
        self.events_anywhere = {}
        for b in banks:
            for g in self.ix[b.name].by['EVNT']:
                self.events_anywhere.setdefault(g, b)
        # mixer buses (group/master/return) of the Master Bank, when it is loaded alongside
        self.mixer = set()
        for b in banks:
            if b.items.get('SNAP') is not None and self.ix[b.name].by['SNAP']:
                for k in ('GBUS', 'MBUS', 'RBUS'):
                    self.mixer |= set(self.ix[b.name].by[k])
        self.nested = Counter()
        for b in banks:
            for v in self.ix[b.name].by['EVIT'].values():
                self.nested[v['EVIB']['event']] += 1

    # -- naming helpers -------------------------------------------------------------------------
    def name(self, g):
        return self.strings.get(g)

    def input_desc(self, ix, g):
        if g in ix.by['PARM']:
            p = ix.by['PARM'][g]['PRMB']
            return OrderedDict(kind='parameter', guid=g, name=p['name'])
        if g in ix.by['TMLN']:
            return OrderedDict(kind='timeline', guid=g)
        return OrderedDict(kind='unknown', guid=g)

    def properties(self, ix, kind, g):
        """PROP list of an object: automation (controllers + curves) and modulators."""
        out = []
        for p in ix.props.get((kind, g), []):
            d = OrderedDict(index=p['index'], name=PROPERTY_NAMES.get(p['index'], (
                'effect_param_%d' % (p['index'] - 1000) if 1000 <= p['index'] < 1100 else None)),
                method=p['method'], type=p['type'])
            mp = ix.by['MAP '].get(p['mapping'])
            check(mp is not None or p['mapping'] == ZERO, 'PROP.mapping -> MAP', self.fails)
            d['mapping'] = [(q['x'], q['y']) for q in mp['points']] if mp else None
            d['automation'] = []
            for cg in p['controllers']:
                c = ix.by['CTRL'].get(cg)
                cv = ix.by['CURV'].get(cg)
                check(c is not None and cv is not None, 'PROP.controller -> CTRL+CURV', self.fails)
                if c is None:
                    continue
                check(c['property_owner'] == g, 'CTRL.property_owner == PRPS owner', self.fails)
                check(c['property_index'] & 0xFFFFFFFF == p['index'], 'CTRL.property_index == PROP.index', self.fails)
                check(c['curve'] == cg and cv['owner'] == cg, 'CTRL.curve == CTRL.guid == CURV.owner', self.fails)
                inp = self.input_desc(ix, c['legacy_input'])
                check(inp['kind'] != 'unknown', 'CTRL.legacy_input -> PARM|TMLN', self.fails)
                tl = inp['kind'] == 'timeline'
                d['automation'].append(OrderedDict(input=inp, curve=[
                    OrderedDict(x=(q['x_u32'] if tl else q['x']), y=q['y'], shape=q['shape'], type=q['type'])
                    for q in cv['points']]))
            d['modulators'] = []
            for mg in p['modulators']:
                m = ix.by['MODU'].get(mg)
                check(m is not None, 'PROP.modulator -> MODU', self.fails)
                if m is None:
                    continue
                m = m.get('MODB', m)
                check(m['owner'] == g, 'MODU.owner == PRPS owner', self.fails)
                check(m['property_index'] & 0xFFFFFFFF == p['index'], 'MODU.property_index == PROP.index', self.fails)
                d['modulators'].append(OrderedDict(type={0: 'ahdsr', 1: 'random', 2: 'envelope', 3: 'lfo'}[m['type']],
                                                   **m['body']))
            out.append(d)
        return out

    # -- instruments ----------------------------------------------------------------------------
    def instrument(self, b, ix, g, placed_on, acc, depth):
        hit = ix.inst.get(g)
        check(hit is not None, 'instrument reference -> instrument', self.fails)
        if hit is None:
            acc['unresolved'] += 1
            return OrderedDict(guid=g, kind='missing')
        kind, v = hit
        body, ikind = INSTRUMENTS[kind]
        I = v['INST']
        acc['kinds'][ikind] += 1
        d = OrderedDict(guid=g, kind=ikind)
        # INST.timeline is the timeline the instrument is placed on (zero for playlist entries and
        # parameter-sheet instruments); checked here.
        check(I['timeline'] == (placed_on or ZERO), 'INST.timeline == placing timeline', self.fails)
        for k in ('volume', 'pitch', 'loop_count', 'flags', 'trigger_chance_percent', 'trigger_delay',
                  'quantization', 'initial_seek_position', 'autopitch_reference', 'offset_3d_distance',
                  'max_polyphony', 'polyphony_limit_behavior'):
            d[k] = I[k]
        d['control_parameter'] = I['control_parameter']
        out = I['routable']['output']
        d['output'] = OrderedDict(bus=out, channel_layout=I['routable']['channel_layout'],
                                  channel_mask=I['routable']['channel_mask'])
        d['properties'] = self.properties(ix, kind, g)
        OBS['inst %s loop_count=%d flags=%d' % (ikind, I['loop_count'], I['flags'])] += 1
        if I['initial_seek_position'] or I['trigger_delay'] != [0.0, 0.0] or I['quantization']['unit']:
            OBS['inst %s seek/delay/quantization set' % ikind] += 1
        if I['control_parameter'] != ZERO:
            OBS['inst %s control_parameter set' % ikind] += 1
        for p in d['properties']:
            OBS['property %s index=%s method=%d type=%d auto=%d mod=%d' % (
                ikind, p['index'] if p['index'] < 100000 else 'stub', p['method'], p['type'],
                len(p['automation']), len(p['modulators']))] += 1
            for m in p['modulators']:
                OBS['modulator %s on %s index=%s' % (m['type'], ikind, p['index'])] += 1
        fades = []
        for p in d['properties']:
            if p['index'] == 4:
                for a in p['automation']:
                    if a['input']['kind'] == 'timeline' and len(a['curve']) == 2:
                        c0, c1 = a['curve']
                        fades.append(OrderedDict(start=c0['x'], end=c1['x'], gain_from=c0['y'], gain_to=c1['y'],
                                                 shape=c0['shape']))
        if fades:
            d['fades'] = fades
        B = v[body]
        if ikind == 'single':
            d['legacy_loading_mode'] = B.get('legacy_loading_mode')
            w = ix.by['WAV '].get(B['waveform'])
            check(w is not None, 'WAIB.waveform -> WAV', self.fails)
            if w is None:
                acc['unresolved'] += 1
            else:
                ok = 0 <= w['sound_bank_index'] < len(b.fsbs) and 0 <= w['subsound_index'] < b.fsbs[w['sound_bank_index']]['count']
                check(ok, 'WAV -> existing FSB5 subsound', self.fails)
                wd = OrderedDict(guid=w['guid'], bank=b.name, fsb=w['sound_bank_index'], subsound=w['subsound_index'])
                if ok:
                    s = b.fsbs[w['sound_bank_index']]['samples'][w['subsound_index']]
                    wd.update(name=s.get('name'), frames=s['frames'], rate=s['rate'], channels=s['channels'])
                    OBS['single routable layout=%d mask=%#x vs sample channels=%d' % (
                        I['routable']['channel_layout'], I['routable']['channel_mask'], s['channels'])] += 1
                    acc['waveforms'].add((b.name, w['sound_bank_index'], w['subsound_index']))
                else:
                    acc['unresolved'] += 1
                d['waveform'] = wd
        elif ikind in ('multi', 'scatterer'):
            pl = v['PLST']
            OBS['playlist %s play_mode=%d selection_mode=%d' % (ikind, pl['play_mode'], pl['selection_mode'])] += 1
            d['playlist'] = OrderedDict(play_mode=pl['play_mode'], selection_mode=pl['selection_mode'], entries=[
                OrderedDict(weight=e['weight'], instrument=self.instrument(b, ix, e['instrument'], None, acc, depth + 1))
                for e in pl['entries']])
            if ikind == 'scatterer':
                for k in ('max_spawn_polyphony', 'spawn_count', 'spawn_interval', 'legacy_range',
                          'spawn_polyphony_limit_behavior'):
                    d[k] = B[k]
        elif ikind == 'programmer':
            d['name'] = B['name']
            acc['programmer'] += 1
        elif ikind == 'silence':
            d['duration'] = B['duration']
        elif ikind == 'event':
            d['snapshot_intensity'] = B['snapshot_intensity']
            eb = self.events_anywhere.get(B['event'])
            check(eb is b, 'EVIB.event -> event in the same bank', self.fails)
            if eb is None or depth > 8:
                acc['unresolved'] += 1
                d['event'] = OrderedDict(guid=B['event'], missing=True)
            else:
                sub = self.event(eb, self.ix[eb.name].by['EVNT'][B['event']], acc, depth + 1)
                pg = {p['guid'] for p in sub['parameters']}
                d['parameter_stubs'] = []
                for st in B['parameter_stubs']:
                    check(st['parameter'] in pg, 'EVIB stub parameter -> nested event parameter', self.fails)
                    d['parameter_stubs'].append(OrderedDict(stub_index=st['stub_index'], parameter=st['parameter'],
                                                            initial_value=st['initial_value']))
                d['event'] = sub
        return d

    # -- events ---------------------------------------------------------------------------------
    def bus(self, ix, kind, g):
        v = ix.by[kind].get(g)
        if v is None:
            return OrderedDict(guid=g, missing=True)
        B = v['BUS ']
        d = OrderedDict(guid=g, kind=kind)
        hb = v[BODIES[kind]]
        if 'routable' in hb:
            d['output'] = hb['routable']['output']
            d['output_path'] = self.name(hb['routable']['output'])
        d['volume'] = B['mixer_strip']['volume']
        d['pitch'] = B['mixer_strip']['pitch']
        effects = []
        for fx in B['prefader_effects'] + B['postfader_effects']:
            if fx in ix.by['BEFF']:
                effects.append(OrderedDict(guid=fx, kind='builtin', dsp_type=ix.by['BEFF'][fx]['BEFB']['dsp_type'],
                                           prefader=fx in B['prefader_effects']))
            elif fx in ix.by['PEFF']:
                effects.append(OrderedDict(guid=fx, kind='plugin', plugin=ix.by['PEFF'][fx]['PEFB']['plugin']))
            elif fx in ix.by['SEFF']:
                rb = ix.by['SEFF'][fx]['SEFB']['return_bus']
                effects.append(OrderedDict(guid=fx, kind='send', return_bus=rb, return_path=self.name(rb)))
            else:
                check(False, 'bus effect -> BEFF|PEFF|SEFF', self.fails)
        d['effects'] = effects
        d['properties'] = self.properties(ix, kind, g)
        return d

    def event(self, b, v, acc, depth=0):
        ix = self.ix[b.name]
        e = v['EVTB']
        g = e['guid']
        d = OrderedDict(guid=g, path=self.name(g))
        # kind: snapshot (EVTB.snapshot set); event (has a strings path); nested (no path, used by an
        # event instrument); unnamed (no path, unused here). referenced_by: event instruments using it.
        d['kind'] = ('snapshot' if e['snapshot'] != ZERO else 'event' if d['path'] else
                     'nested' if g in self.nested else 'unnamed')
        d['referenced_by'] = self.nested.get(g, 0)
        if e['snapshot'] != ZERO:
            check(e['snapshot'] in ix.by['SNAP'], 'EVTB.snapshot -> SNAP', self.fails)
        for k in ('max_polyphony', 'priority', 'scheduling_mode', 'polyphony_limit_behavior', 'doppler_scale',
                  'legacy_u8'):
            d[k] = e[k]
        d['user_properties'] = e['user_floats'] + e['user_strings']
        if d['kind'] == 'snapshot':
            check(e['input_bus'] == ZERO, 'snapshot EVTB.input_bus == zero', self.fails)
        else:
            check(e['input_bus'] in ix.by['IBUS'], 'EVTB.input_bus -> IBUS', self.fails)
            d['input_bus'] = self.bus(ix, 'IBUS', e['input_bus'])
            o = d['input_bus'].get('output')
            if o != ZERO and self.mixer:
                check(o in self.mixer, 'IBUS.routable.output -> mixer bus (Master Bank)', self.fails)
        check(e['master_track'] in ix.by['MBUS'], 'EVTB.master_track -> MBUS', self.fails)
        d['master_track'] = self.bus(ix, 'MBUS', e['master_track'])
        tracks = [gb for gb, gv in ix.by['GBUS'].items() if gv['GBSB']['routable']['output'] == e['master_track']]
        d['tracks'] = [self.bus(ix, 'GBUS', gb) for gb in sorted(tracks)]
        track_set = set(tracks) | {e['master_track']}
        d['properties'] = self.properties(ix, 'EVNT', g)
        # parameters (each event-local in 1.x): PMLO guid == PARM guid
        params = []
        pset = set()
        for pg in e['parameter_layouts']:
            pl = ix.by['PMLO'].get(pg)
            pr = ix.by['PARM'].get(pg)
            check(pl is not None and pr is not None, 'EVTB.parameter_layouts -> PMLO+PARM', self.fails)
            if pl is None or pr is None:
                acc['unresolved'] += 1
                continue
            P, R_ = pl['PMLB'], pr['PRMB']
            check(P['parameter'] == pg, 'PMLB.parameter == PMLB.guid', self.fails)
            check(P['legacy_parent'] == g, 'PMLB.legacy_parent == owning event', self.fails)
            check(R_['legacy_guids'] == [pg], 'PRMB.legacy_guids == [itself]', self.fails)
            for cg in pl['CTRO']:
                check(ix.by['CTRL'].get(cg, {}).get('legacy_input') == pg, 'PMLO.CTRO controller input == parameter', self.fails)
            pd = OrderedDict(guid=pg, name=R_['name'], type=R_['type'], minimum=R_['minimum'], maximum=R_['maximum'],
                             default=R_['default'], velocity=R_['velocity'], seek_speed=R_['seek_speed'],
                             controllers=len(pl['CTRO']))
            pd['properties'] = self.properties(ix, 'PARM', pg)
            pd['instruments'] = []
            for bx in P['trigger_boxes']:
                pd['instruments'].append(OrderedDict(start=bx['start'], length=bx['length'],
                                                     instrument=self.instrument(b, ix, bx['instrument'], None, acc, depth)))
            params.append(pd)
            OBS['parameter type=%d' % R_['type']] += 1
            for bx in P['trigger_boxes']:
                OBS['parameter-sheet instrument'] += 1
            pset.add(pg)
        d['parameters'] = params
        # timeline
        t = ix.by['TMLN'].get(e['timeline'])
        check(t is not None, 'EVTB.timeline -> TMLN', self.fails)
        if t is None:
            acc['unresolved'] += 1
            return d
        T = t['TLNB']
        check(T['legacy_parent'] == g, 'TLNB.legacy_parent == owning event', self.fails)
        for cg in t['CTRO']:
            check(ix.by['CTRL'].get(cg, {}).get('legacy_input') == T['guid'], 'TMLN.CTRO controller input == timeline', self.fails)
        tl = OrderedDict(guid=T['guid'], instruments=[])
        end = 0
        for lst, timelocked in ((T['trigger_boxes'], False), (T['timelocked_trigger_boxes'], True)):
            for bx in lst:
                inst = self.instrument(b, ix, bx['instrument'], T['guid'], acc, depth)
                o = inst.get('output', {}).get('bus')
                check(o in track_set, 'timeline instrument output -> event track/master track', self.fails)
                tl['instruments'].append(OrderedDict(start=bx['start'], length=bx['length'], timelocked=timelocked,
                                                     instrument=inst))
                w = inst.get('waveform')
                if w and 'frames' in w:
                    fr = w['frames']
                    rel = ('eq' if abs(bx['length'] - fr) <= 1 else
                           'eq_if_scaled_to_48k' if abs(bx['length'] - fr * 48000.0 / w['rate']) <= 2 else
                           'shorter' if bx['length'] < fr else 'longer')
                    OBS['single placement length vs frames: rate=%d %s' % (w['rate'], rel)] += 1
                for f_ in inst.get('fades', []):
                    check(bx['start'] <= f_['start'] <= f_['end'] <= bx['start'] + bx['length'] + 1,
                          'fade curve (u32 X) lies inside its placement (+1 sample)', self.fails)
                    if f_['end'] == bx['start'] + bx['length'] + 1:
                        OBS['fade ends 1 sample after its placement'] += 1
                OBS['placement %s on %s list' % (inst['kind'], 'timelocked' if timelocked else 'async')] += 1
                end = max(end, bx['start'] + bx['length'])
        tl['instruments'].sort(key=lambda x: (x['start'], not x['timelocked']))
        tl['end'] = end
        markers = {m['guid']: m for m in T['named_markers']}
        tl['markers'] = [OrderedDict(guid=m['guid'], position=m['position'], name=m['name']) for m in T['named_markers']]
        tl['tempo_markers'] = T['tempo_markers']
        tl['legacy_u32s'] = T['legacy_u32s']
        OBS['timeline tempo_markers=%d legacy_u32s=%d named_markers=%d' % (
            len(T['tempo_markers']), len(T['legacy_u32s']), len(T['named_markers']))] += 1
        trs = []
        for x in t['TRNS']:
            r, tt = x['TRNB'], x['TRTL']
            check(r['destination'] in markers, 'TRNB.destination -> named marker of the timeline', self.fails)
            cond = r['condition'] if 'condition' in r else (r['conditions'][0] if r['conditions'] else
                                                            OrderedDict(parameter=ZERO, minimum=0.0, maximum=0.0))
            check(len(r.get('conditions', [])) <= 1, 'TRNB has at most one condition', self.fails)
            check(cond['parameter'] == ZERO or cond['parameter'] in pset, 'TRNB.condition.parameter -> event parameter', self.fails)
            kind = ('loop' if r['destination'] == r['guid'] else 'transition')
            tr = OrderedDict(guid=r['guid'], kind=kind, start=r['start'], end=r['end'], destination=r['destination'],
                             destination_position=markers.get(r['destination'], {}).get('position'),
                             condition=(None if cond['parameter'] == ZERO else cond),
                             quantization=r['quantization'], chance_percent=r['chance_percent'],
                             flags=r['flags'], legacy_bool=r['legacy_bool_38'])
            tt = tt or OrderedDict(length=0, first_list=[], timelocked_trigger_boxes=[], triggered_trigger_boxes=[],
                                   lead_in=0, lead_out=0, lead_in_curves=[], lead_out_curves=[], curve_mapping=ZERO)
            tr['transition_timeline'] = OrderedDict((k, tt[k]) for k in tt)
            for lst in (tt['timelocked_trigger_boxes'], tt['triggered_trigger_boxes']):
                for bx in lst:
                    acc['transition_instruments'] += 1
            trs.append(tr)
            OBS['transition %s flags=%d legacy_bool=%d cond=%s quant=%s' % (
                kind, r['flags'], r['legacy_bool_38'], tr['condition'] is not None,
                tuple(r['quantization'].values()))] += 1
            if any(tt[k] for k in ('length', 'first_list', 'timelocked_trigger_boxes', 'triggered_trigger_boxes',
                                   'lead_in', 'lead_out', 'lead_in_curves', 'lead_out_curves')) or tt['curve_mapping'] != ZERO:
                OBS['TRTL non-empty'] += 1
        tl['transitions'] = trs
        d['timeline'] = tl
        return d

    def bank_events(self, b):
        ix = self.ix[b.name]
        events = []
        stats = Counter()
        kinds = Counter()
        for g, v in ix.by['EVNT'].items():
            acc = dict(kinds=Counter(), waveforms=set(), unresolved=0, programmer=0, transition_instruments=0)
            d = self.event(b, v, acc)
            if acc['unresolved'] or acc['transition_instruments']:
                st = 'unresolved'
            elif acc['waveforms'] and acc['programmer']:
                st = 'waveforms+programmer'
            elif acc['waveforms']:
                st = 'waveforms'
            elif acc['programmer']:
                st = 'programmer'
            elif sum(acc['kinds'].values()):
                st = 'no_audio_instruments'
            else:
                st = 'no_instruments'
            d['status'] = st
            d['waveform_count'] = len(acc['waveforms'])
            stats[(d['kind'], st)] += 1
            events.append(d)
        for kind, (body, ikind) in INSTRUMENTS.items():
            kinds[ikind] += len(ix.by[kind])
        return events, stats, kinds


def bank_checks(b, ix, strings, fails):
    """Bank-level structural checks that do not need the event walk."""
    # every instrument referenced exactly once (placement, playlist entry or parameter-sheet box)
    refs = Counter()
    for t in ix.by['TMLN'].values():
        for bx in t['TLNB']['trigger_boxes'] + t['TLNB']['timelocked_trigger_boxes']:
            refs[bx['instrument']] += 1
    for p in ix.by['PMLO'].values():
        for bx in p['PMLB']['trigger_boxes']:
            refs[bx['instrument']] += 1
    for k in ('MUIT', 'SPIT'):
        for v in ix.by[k].values():
            for e in v['PLST']['entries']:
                refs[e['instrument']] += 1
    for g in ix.inst:
        check(refs[g] == 1, 'instrument referenced exactly once', fails)
    # waveform table vs FSB: WAV subsound indices are a permutation of each FSB's samples
    per = defaultdict(list)
    for w in ix.by['WAV '].values():
        per[w['sound_bank_index']].append(w['subsound_index'])
    for i, fsb in enumerate(b.fsbs):
        check(sorted(per.get(i, [])) == list(range(fsb['count'])), 'WAV subsounds == permutation of FSB samples', fails)
    check(set(per) <= set(range(len(b.fsbs))), 'WAV.sound_bank_index < SND count', fails)
    # every WAV is used by at least one waveform instrument
    used = {v['WAIB']['waveform'] for v in ix.by['WAIT'].values()}
    for g in ix.by['WAV ']:
        check(g in used, 'WAV used by a waveform instrument', fails)
    # bank GUID -> bank:/ path
    if strings:
        bg = b.items['BNKI'][0]['guid']
        check(strings.get(bg, '').startswith('bank:/'), 'BNKI.guid -> bank:/ path', fails)
    # instrument outputs: GBUS of an event (or zero for playlist entries / nested)
    for g, (k, v) in ix.inst.items():
        o = v['INST']['routable']['output']
        check(o == ZERO or o in ix.by['GBUS'] or o in ix.by['MBUS'], 'INST.routable.output -> GBUS|MBUS|zero', fails)


def load_strings(path):
    data = open(path, 'rb').read()
    st = [c for c in stdt_layout.riff_chunks(data) if c[0].endswith('/STDT')]
    assert len(st) == 1, 'strings bank without one STDT'
    _, off, size = st[0]
    t = stdt_layout.parse_stdt(data[off + 8:off + 8 + size])
    strs, _ = stdt_layout.verify(t)
    return OrderedDict((stdt_layout.guid_str(g), s) for g, s in zip(t['guids'], strs))


def summarize(paths):
    """Aggregate the per-bank *.summary.json files written by --out."""
    tot = Counter()
    kinds = Counter()
    checks = Counter()
    chunks = Counter()
    obs = Counter()
    ev_guids = defaultdict(list)
    banks = []
    for p in sorted(paths):
        s = json.load(open(p))
        banks.append(s['bank'])
        for k, v in s['status'].items():
            tot[k] += v
        for k, v in s['instrument_kinds'].items():
            kinds[k] += v
        for k, v in s['checks'].items():
            checks[k] += v
        for k, v in s['decoded'].items():
            chunks[k] += v
        for k, v in s.get('observations', {}).items():
            obs[k] += v
        for g, path, kind in s['events']:
            ev_guids[g].append((s['bank'], path, kind))
    print('banks (%d): %s' % (len(banks), ', '.join(banks)))
    print('events by (kind | status):')
    for k, v in sorted(tot.items()):
        print('   %-40s %6d' % (k, v))
    print('instrument objects by kind:', dict(kinds))
    print('chunks decoded exactly:', dict(sorted(chunks.items())))
    print('checks (name | pass/fail):')
    for k, v in sorted(checks.items()):
        print('   %-70s %7d' % (k, v))
    print('observations:')
    for k, v in sorted(obs.items()):
        print('   %-90s %7d' % (k, v))
    dup = {g: v for g, v in ev_guids.items() if len(v) > 1}
    print('event GUIDs in more than one bank: %d' % len(dup))
    for g, v in list(dup.items())[:10]:
        print('   ', g, v)
    return ev_guids


def main():
    args = sys.argv[1:]
    opt = lambda k: args[args.index(k) + 1] if k in args else None
    strings_path, out = opt('--strings'), opt('--out')
    if '--summarize' in args:
        d = opt('--summarize')
        ev = summarize([os.path.join(d, f) for f in os.listdir(d) if f.endswith('.summary.json')])
        if strings_path:
            strings = load_strings(strings_path)
            allev = set(ev)
            snaps = {g for g, v in ev.items() if any(k == 'snapshot' for _, _, k in v)}
            sev = {g for g, s in strings.items() if s.startswith('event:/')}
            ssn = {g for g, s in strings.items() if s.startswith('snapshot:/')}
            print('strings: %d event:/ paths, %d snapshot:/ paths' % (len(sev), len(ssn)))
            print('  event:/ GUIDs found as EVTB in these banks: %d of %d' % (len(sev & allev), len(sev)))
            print('  snapshot:/ GUIDs found as snapshot EVTB: %d of %d' % (len(ssn & snaps), len(ssn)))
            print('  EVTB GUIDs with no string: %d (%s)' % (len(allev - set(strings)), Counter(
                k for g in allev - set(strings) for _, _, k in ev[g])))
            print('  EVTB GUIDs whose string is not event:/ or snapshot:/: %d' % len(
                {g for g in allev & set(strings) if not strings[g].startswith(('event:/', 'snapshot:/'))}))
            for g in sorted(sev - allev)[:10]:
                print('     event:/ string with no EVTB in these banks', g, strings[g])
        return
    tree = '--tree' in args
    skip = {'--strings', '--out', '--summarize'}
    banks = [a for i, a in enumerate(args) if not a.startswith('--') and (i == 0 or args[i - 1] not in skip)]
    strings = load_strings(strings_path) if strings_path else None
    loaded = [Bank(b) for b in banks]
    fails = []
    res = Resolver(loaded, strings, fails)
    for b in loaded:
        CHECKS.clear()
        OBS.clear()
        del fails[:]
        ix = res.ix[b.name]
        bank_checks(b, ix, strings, fails)
        events, stats, kinds = res.bank_events(b)
        print('== %s  FMT %#x/%#x  %d bytes  bank %s %s' % (
            b.name, b.fmt['file_version'], b.fmt['compat_version'], b.flen, b.items['BNKI'][0]['guid'],
            (strings or {}).get(b.items['BNKI'][0]['guid'])))
        print('   decoded exactly:', dict(sorted(b.decoded.items())))
        print('   not decoded:', dict(b.skipped), '| FSBs (count, codec):', [(x['count'], x['codec']) for x in b.fsbs])
        print('   events (kind, status):', dict(sorted(stats.items())))
        print('   instrument objects:', dict(kinds))
        bad = sorted({k for k, ok in CHECKS if not ok})
        print('   checks: %d passed, %d failed%s' % (sum(v for (k, ok), v in CHECKS.items() if ok),
                                                  sum(v for (k, ok), v in CHECKS.items() if not ok),
                                                  (' -> ' + '; '.join('%s x%d' % (k, CHECKS[(k, False)]) for k in bad)) if bad else ''))
        if tree:
            for k, cnt in sorted(b.seq.items()):
                for seq, c in cnt.items():
                    print('   %-12s %5d  %s' % (k, c, ' '.join(seq)))
        if out:
            os.makedirs(out, exist_ok=True)
            doc = OrderedDict(bank=b.name, bank_guid=b.items['BNKI'][0]['guid'],
                              bank_path=(strings or {}).get(b.items['BNKI'][0]['guid']), fmt=b.fmt,
                              fsbs=[OrderedDict(offset=x['offset'], codec=x['codec'], count=x['count']) for x in b.fsbs],
                              timeline_units='samples at 48 kHz [INF: lengths equal FSB frame counts]',
                              events=events)
            with open(os.path.join(out, b.name + '.events.json'), 'w') as f:
                json.dump(doc, f, indent=1)
            summ = OrderedDict(bank=b.name, status={'%s | %s' % k: v for k, v in stats.items()},
                               instrument_kinds=kinds, decoded=b.decoded,
                               checks={'%s | %s' % (k, 'pass' if ok else 'FAIL'): v for (k, ok), v in CHECKS.items()},
                               observations=OBS,
                               events=[(e['guid'], e['path'], e['kind']) for e in events])
            with open(os.path.join(out, b.name + '.summary.json'), 'w') as f:
                json.dump(summ, f, indent=1)


if __name__ == '__main__':
    main()
