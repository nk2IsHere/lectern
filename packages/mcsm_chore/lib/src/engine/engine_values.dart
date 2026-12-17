// The values pass's property and texture values as records of the pose
// store, mixed by its value system.
part of 'engine.dart';

/// The key slots of every engine. A slot is a property's crc, its transient
/// form with flag 0x100000 or a texture value's kind and crc.
final _mixSlots = <String, int>{};

/// Per slot the crc of its property or texture value, its use and a texture
/// value's kind.
final _mixCrc = <String>[];
final _mixUse = <int>[];
final _mixTexture = <int>[];

/// The uses of a key slot.
const _usePersistent = 0, _useTransient = 1, _useTexture = 2;

/// Per slot whether its key is `Scene: Location Info`'s, which a nested
/// mixer's `dropLocation` leaves out.
final _mixLocation = <bool>[];

// alloc-cold: once per mixing key
int _mixSlot(String key, String crc, int use, int texture) {
  final s = _mixSlots[key];
  if (s != null) return s;
  final n = _mixCrc.length;
  _mixCrc.add(crc);
  _mixUse.add(use);
  _mixTexture.add(texture);
  _mixLocation.add(key.startsWith(_locationKey));
  return _mixSlots[key] = n;
}

/// [c]'s mixer kind, as the first write of its key picks the mixer's ops.
int _kindOf(Control c) {
  final k = c.valueKind;
  if (k >= 0) return k;
  return c.valueKind = c.floats != null
      ? kindFloat
      : c.isColor
      ? kindVector
      : c.type.startsWith('Handle<')
      ? kindHandle
      : c.type == 'LocationInfo'
      ? kindLocation
      : kindStepped;
}

extension ChoreEngineValues on ChoreEngine {
  /// The offset in `ValueOut.out` of the Mover parts of [slot]'s value mix
  /// in this evaluation, -1 when its records had no joint value.
  int _moversAt(_AgentSlot slot) {
    final o = slot.values;
    if (o == null || o.frame != _evals || o.joints == 0 || !o.committed) {
      return -1;
    }
    final t = poses.tables.valueOut, id = slot.valueId;
    return t.outOffset(id) + t.count(id) * valueWords;
  }

  /// [agent]'s value records of this evaluation, emptied at the first ask
  /// in it.
  ValueOps _valueOpsFor(String agent) {
    final s = _slotOf(agent);
    // alloc: an agent's first values
    final o = s.values ??= ValueOps();
    if (o.frame != _evals) _valueOpsAgain(s, o);
    return o;
  }

  /// Empties [o], the value records of [s], for this evaluation.
  ValueOps _valueOpsAgain(_AgentSlot s, ValueOps o) {
    o
      ..reset(_evals)
      ..transientUnder = rules.transientUnderPersistent
          ? mergeTransientUnder
          : 0;
    _valuePending.add(s);
    return o;
  }

  /// The first row of [c]'s curves in the pose store's curves table, its
  /// float curve's or its channels' curves', which are consecutive.
  int _curveRowOf(Control c) {
    final a = poses.assets;
    if (identical(c.curveOwner, a)) return c.curveRow;
    return _newCurveRow(c, a);
  }

  // alloc-cold: a value's first mix in a store
  int _newCurveRow(Control c, PoseAssets a) {
    final f = c.floats;
    int row;
    if (f != null) {
      row = a.curve(f);
    } else {
      final cs = c.channelCurves!;
      row = a.curve(cs[0]);
      for (var i = 1; i < cs.length; i++) {
        if (a.curve(cs[i]) != row + i) {
          throw StateError('the channels of ${c.name} are not consecutive');
        }
      }
    }
    c
      ..curveOwner = a
      ..curveRow = row;
    return row;
  }

  /// Writes the finish of each agent whose records this evaluation wrote,
  /// copies the records of those with values into the pose store and mixes
  /// them. The finish is of the agent's layer of the values pass, or of
  /// [only] for every agent when given.
  void _runValues([_Layer? only]) {
    final pending = _valuePending, perAgent = _perAgent;
    if (pending.isEmpty) return;
    final store = poses, run = store.newRun();
    var any = false;
    for (var i = 0; i < pending.length; i++) {
      final s = pending[i], o = s.values!;
      final layer = only ?? perAgent[s.name];
      o.committed = false;
      if ((o.values == 0 && o.joints == 0) ||
          layer == null ||
          layer.values < 0) {
        continue;
      }
      o.writeFinish(layer.values);
      if (s.valueId < 0 || !identical(s.valueStore, store)) {
        s
          ..valueId = store.spawnValues()
          ..valueStore = store;
      }
      store.commitValues(s.valueId, o, run);
      o.committed = true;
      any = true;
    }
    pending.clear();
    if (any) store.runValues(run);
  }

  /// Fills the maps of [target], the state of [slot]'s agent, from the
  /// outputs of its value mix. The persistent values go into [_readProps],
  /// the transient ones into [_readTransient] and the texture values into
  /// [textureValues]. Each map is taken when it gets its first value, and is
  /// null without one.
  void _readValues(_AgentSlot slot, AgentState target) {
    _readProps = null;
    _readTransient = null;
    final o = slot.values;
    if (o == null || o.frame != _evals || o.values == 0 || !o.committed) {
      return;
    }
    final t = poses.tables.valueOut, id = slot.valueId;
    final n = t.count(id), d = t.outData, o0 = t.outOffset(id);
    Map<String, Object?>? props, transient;
    for (var i = 0; i < n; i++) {
      final at = o0 + i * valueWords;
      final s = d[at].toInt(), info = d[at + 1].toInt();
      final kind = info & 15;
      final Object? value = kind == kindFloat
          ? d[at + 4]
          : kind == kindVector
          // alloc: a vector value, as the mixer's own lists were
          ? [for (var k = 0; k < info >> 4; k++) d[at + 4 + k]]
          : o.objects[d[at + 3].toInt()];
      final crc = _mixCrc[s];
      switch (_mixUse[s]) {
        case _useTexture:
          (textureValues[slot.name] ??= []).add(
            TextureValue(
              _Layer._textureNames[crc] ?? crc,
              _mixTexture[s],
              value,
              d[at + 2],
            ),
          );
        case _useTransient:
          (transient ??= (target._ownTransient ??= KeptMap())
                ..clear())[_names[crc] ?? crc] =
              value;
        default:
          (props ??= (target._ownProps ??= KeptMap())
                ..clear())[_names[crc] ?? crc] =
              value;
      }
    }
    _readProps = props;
    _readTransient = transient;
  }
}
