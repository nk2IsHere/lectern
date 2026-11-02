//! Bus strips and their DSP chains (strip.dart).

use super::*;

// ---------------------------------------------------------------- strips

pub(crate) trait Sink {
    fn prop(&mut self, owner: i32, index: i64) -> Option<f64>;
    fn send(&mut self, fx: &'static Fx, buf: &[f32], mono: bool);
    fn sidechain(&mut self, targets: &[i32], buf: &[f32], keys: &mut Keys);
    /// An echo was asked for a longer delay than it was built for.
    fn refused(&mut self, fx: &'static Fx);
}

pub(crate) enum Stage {
    Fader,
    Effect {
        fx: &'static Fx,
        dsp: Dsp,
        key: Option<usize>,
    },
    Send(&'static Fx),
    Tap(&'static Fx),
}

static NO_BUS: Bus = Bus {
    guid: -1,
    kind: -1,
    output: -1,
    output_path: -1,
    path: -1,
    volume: 0.0,
    layout: 3,
    fx: Vec::new(),
    props: Vec::new(),
};

/// What building needs: the model, and the collector instances' pools are
/// handed to.
pub struct Build<'a> {
    pub m: &'static Model,
    pub garbage: &'a basedrop::Handle,
}

pub struct Strip {
    pub(crate) def: &'static Bus,
    pub(crate) mono: bool,
    pub(crate) st: Vec<Stage>,
    pub(crate) input: Vec<f32>,
    pub(crate) output: Vec<f32>,
    pub(crate) out_mono: bool,
    gain: Option<f64>,
    /// Dart's BusStrip.faderFrom/To: a gain ramp the owner applies at the
    /// fader this pass (an event's master track: the instance volume).
    pub(crate) fader_from: f64,
    pub(crate) fader_to: f64,
    last_peak: f64,
    end_peak: f64,
}

/// The largest value automation, modulators or snapshots can give a
/// property (an upper bound): a mapped property's map ends there; else the
/// curves' and the modulators' largest values add to [base].
fn prop_max(p: &Prop, base: f64) -> f64 {
    if let Some(m) = &p.map {
        return m.y.iter().copied().fold(base, f64::max);
    }
    let mut v = base;
    for a in &p.autos {
        v += a.curve.y.iter().copied().fold(0.0, f64::max);
    }
    for m in &p.mods {
        v += m.min.abs().max(m.max.abs()) / 100.0;
    }
    v
}

/// The longest delay (frames) an echo can be asked for: its stored or
/// default delay, its automation and modulators, snapshots of it.
fn echo_room(m: &Model, fx: &Fx, keys: &[(i32, i64, Prop)]) -> i64 {
    let mut ms: f64 = 500.0;
    if let Some(p) = fx.params.first() {
        if p.has_num {
            ms = ms.max(p.value);
        }
    }
    let base = ms;
    for p in fx
        .props
        .iter()
        .chain(keys.iter().filter(|k| k.0 == fx.guid).map(|k| &k.2))
    {
        if p.index == 1000 {
            ms = ms.max(prop_max(p, base));
        }
    }
    for d in &m.snaps {
        for en in &d.snap {
            if en.target == fx.guid && en.prop == 1000 {
                ms = ms.max(en.value);
            }
        }
    }
    dround(ms * RATE_F / 1000.0).max(1)
}

fn create_dsp(b: &Build, fx: &'static Fx, keys: &[(i32, i64, Prop)]) -> Option<Dsp> {
    if fx.dsp < 0 {
        return None;
    }
    let echo = if fx.dsp == crate::dsp::ECHO {
        echo_room(b.m, fx, keys)
    } else {
        0
    };
    let mut d = Dsp::new(fx.dsp, &b.m.taps, echo)?;
    fx_params(&mut d, fx);
    Some(d)
}

/// The effect's stored parameters, as a new DSP takes them.
fn fx_params(d: &mut Dsp, fx: &'static Fx) {
    for (i, p) in fx.params.iter().enumerate() {
        match p.ty {
            0 | 1 => d.set(i, p.value),
            2 => d.set(i, if p.bool_value { 1.0 } else { 0.0 }),
            3 => {
                if d.is_compressor() && i == 5 {
                    d.set_use_sidechain(p.sc_enable);
                }
            }
            _ => {}
        }
    }
}

impl Strip {
    pub(crate) fn empty() -> Strip {
        Strip {
            def: &NO_BUS,
            mono: false,
            st: Vec::new(),
            input: Vec::new(),
            output: Vec::new(),
            out_mono: false,
            gain: None,
            fader_from: 1.0,
            fader_to: 1.0,
            last_peak: 0.0,
            end_peak: 0.0,
        }
    }

    /// The strip of bus [def] for passes of up to [frames] frames; effects
    /// the mixer doesn't have go to [unsupported]. [keys]: the automation
    /// its effects can be given (an instance's).
    pub(crate) fn build(
        b: &Build,
        def: &'static Bus,
        frames: usize,
        keys: &[(i32, i64, Prop)],
        unsupported: &mut Vec<&'static Fx>,
    ) -> Strip {
        let mut pre = Vec::new();
        let mut post = Vec::new();
        for fx in &def.fx {
            if fx.bypass {
                continue;
            }
            let stage = match fx.kind {
                FX_SEND => Stage::Send(fx),
                FX_SIDECHAIN => {
                    if fx.inactive {
                        continue;
                    }
                    Stage::Tap(fx)
                }
                FX_BUILTIN | FX_PLUGIN => match create_dsp(b, fx, keys) {
                    Some(dsp) => Stage::Effect { fx, dsp, key: None },
                    None => {
                        unsupported.push(fx);
                        continue;
                    }
                },
                _ => continue,
            };
            if fx.prefader {
                pre.push(stage);
            } else {
                post.push(stage);
            }
        }
        pre.push(Stage::Fader);
        pre.extend(post);
        Strip {
            def,
            mono: def.layout == 2,
            st: pre,
            input: vec![0.0; frames * 2],
            output: vec![0.0; frames * 2],
            out_mono: false,
            gain: None,
            fader_from: 1.0,
            fader_to: 1.0,
            last_peak: 0.0,
            end_peak: 0.0,
        }
    }

    /// As built (Dart's new strip), in the memory it has.
    pub(crate) fn reset(&mut self) {
        self.out_mono = false;
        self.gain = None;
        self.fader_from = 1.0;
        self.fader_to = 1.0;
        self.last_peak = 0.0;
        self.end_peak = 0.0;
        for s in self.st.iter_mut() {
            if let Stage::Effect { fx, dsp, .. } = s {
                dsp.reset();
                fx_params(dsp, fx);
            }
        }
    }

    /// The PAN DSPs here take the event's 3D position.
    pub(crate) fn set_spatial(&mut self, azimuth: f64, distance: f64) {
        for s in self.st.iter_mut() {
            if let Stage::Effect { dsp, .. } = s {
                if dsp.kind == crate::dsp::PAN {
                    dsp.set_spatial(azimuth, distance);
                }
            }
        }
    }

    pub(crate) fn effect(&mut self, guid: i32) -> Option<&mut Dsp> {
        for s in self.st.iter_mut() {
            if let Stage::Effect { fx, dsp, .. } = s {
                if fx.guid == guid {
                    return Some(dsp);
                }
            }
        }
        None
    }

    /// A pass of [frames] (no more than the strip was built for).
    pub(crate) fn begin(&mut self, frames: usize) {
        self.input[..frames * 2].fill(0.0);
    }

    pub(crate) fn add(&mut self, buf: &[f32], frames: usize, src_mono: bool) {
        // A strip taken out while it processes (a send into itself).
        if self.input.len() < frames * 2 {
            return;
        }
        let inp = &mut self.input;
        if src_mono == self.mono {
            for i in 0..frames * 2 {
                inp[i] = (inp[i] as f64 + buf[i] as f64) as f32;
            }
        } else if src_mono {
            for i in 0..frames * 2 {
                inp[i] = (inp[i] as f64 + buf[i] as f64 * UPMIX) as f32;
            }
        } else {
            for i in 0..frames {
                let m = (buf[i * 2] as f64 + buf[i * 2 + 1] as f64) * UPMIX;
                inp[i * 2] = (inp[i * 2] as f64 + m) as f32;
                inp[i * 2 + 1] = (inp[i * 2 + 1] as f64 + m) as f32;
            }
        }
    }

    fn keyed(&self, keys: &Keys) -> bool {
        for s in &self.st {
            if let Stage::Effect { dsp, key, .. } = s {
                if dsp.is_compressor()
                    && dsp.use_sidechain()
                    && key.is_some_and(|k| keys.slot[k].is_some())
                {
                    return true;
                }
            }
        }
        for s in &self.st {
            if let Stage::Effect { dsp, .. } = s {
                if dsp.ringing() {
                    return true;
                }
            }
        }
        false
    }

    pub(crate) fn quiet(&self, keys: &Keys) -> bool {
        self.end_peak < 1e-7 && !self.keyed(keys)
    }

    pub(crate) fn process(
        &mut self,
        frames: usize,
        sink: &mut dyn Sink,
        keys: &mut Keys,
        scratch: &mut [f32],
    ) {
        let n2 = frames * 2;
        let mut in_peak = 0.0f64;
        for i in 0..n2 {
            let a = (self.input[i] as f64).abs();
            if a > in_peak {
                in_peak = a;
            }
        }
        if in_peak == 0.0 && self.last_peak < 1e-7 && !self.keyed(keys) {
            let guid = self.def.guid;
            let vol = self.def.volume;
            for k in 0..self.st.len() {
                match &mut self.st[k] {
                    Stage::Fader => {
                        self.gain = Some(db_gain(sink.prop(guid, 0).unwrap_or(vol)));
                    }
                    Stage::Effect { dsp, key, .. } => {
                        let keyed = key.is_some_and(|k| keys.slot[k].is_some());
                        if dsp.idle(frames as i64, keyed) {
                            if let Some(k) = *key {
                                keys.slot[k] = None;
                            }
                        }
                    }
                    _ => {}
                }
            }
            self.output[..n2].fill(0.0);
            self.out_mono = self.mono;
            self.end_peak = 0.0;
            return;
        }
        self.output[..n2].copy_from_slice(&self.input[..n2]);
        let mut m = self.mono;
        for k in 0..self.st.len() {
            match &mut self.st[k] {
                Stage::Fader => {
                    let g = db_gain(sink.prop(self.def.guid, 0).unwrap_or(self.def.volume));
                    let g0 = self.gain.unwrap_or(g);
                    self.gain = Some(g);
                    let (e0, e1) = (self.fader_from, self.fader_to);
                    let out = &mut self.output;
                    for i in 0..frames {
                        let kk = (g0 + (g - g0) * (i as f64 / frames as f64))
                            * (e0 + (e1 - e0) * (i as f64 / frames as f64));
                        out[i * 2] = (out[i * 2] as f64 * kk) as f32;
                        out[i * 2 + 1] = (out[i * 2 + 1] as f64 * kk) as f32;
                    }
                }
                Stage::Effect { fx, dsp, key } => {
                    for i in 0..dsp.nparams() {
                        if let Some(v) = sink.prop(fx.guid, 1000 + i as i64) {
                            dsp.set(i, v);
                        }
                    }
                    {
                        let kk = key.and_then(|k| keys.slot[k]).map(|i| &keys.pool[i][..]);
                        m = dsp.process(&mut self.output, frames, m, kk);
                    }
                    if dsp.take_refused() {
                        sink.refused(fx);
                    }
                    if dsp.is_compressor() {
                        if let Some(k) = *key {
                            keys.slot[k] = None;
                        }
                    }
                }
                Stage::Send(fx) => {
                    let fx = *fx;
                    let g = db_gain(sink.prop(fx.guid, 0).unwrap_or(fx.level));
                    if g == 0.0 {
                        continue;
                    }
                    for i in 0..n2 {
                        scratch[i] = (self.output[i] as f64 * g) as f32;
                    }
                    sink.send(fx, &scratch[..n2], m);
                }
                Stage::Tap(fx) => {
                    let fx = *fx;
                    sink.sidechain(&fx.targets, &self.output[..n2], keys);
                }
            }
        }
        self.out_mono = m;
        let (mut out_peak, mut end_peak) = (0.0f64, 0.0f64);
        let end = frames.saturating_sub(64) * 2;
        for i in 0..n2 {
            let a = (self.output[i] as f64).abs();
            if a > out_peak {
                out_peak = a;
            }
            if i >= end && a > end_peak {
                end_peak = a;
            }
        }
        self.last_peak = out_peak;
        self.end_peak = end_peak;
    }
}
