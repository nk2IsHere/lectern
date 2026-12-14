part of 'engine.dart';

extension _ChoreGather on ChoreEngine {
  _Layer _gather(ChoreAgentInst ai, SkeletonData? sk, {JointValue? frame}) {
    final layer = _layer(sk);
    final stem = _stemAi(ai);
    // Kind-4 values of the resource (and nested mixes) are dropped on
    // mFlags & 1 of the resource or of the receiving chore agent (see
    // formats/telltale/chore-values.md, "Clip movers and targeted blocking").
    final agentDrops = ai.agent.flags & 1 != 0;
    // A chore that moves no agent (ChoreInst.dropsMovers: S2's style idles)
    // drops its kind-4 values as mFlags & 1 does, not its Location Info.
    final moverDrops = agentDrops || ai.inst.dropsMovers;
    if (_wantValues) {
      final hk = _transientKeys(ai);
      if (hk.isNotEmpty) layer.addHeld(hk);
    }
    // The pose mixer's entries go in its own list order (_PoseOrder), the
    // other values in resource order: both halves at once take two loops.
    switch (_pass) {
      case _Pass.joints:
        _gatherLoop(
          ai,
          sk,
          frame,
          layer,
          stem,
          agentDrops,
          moverDrops,
          _poseOrder(ai, sk, stem),
        );
      case _Pass.nonJoints:
        _gatherLoop(
          ai,
          sk,
          frame,
          layer,
          stem,
          agentDrops,
          moverDrops,
          _indexOrder(ai),
        );
      case _Pass.all:
        try {
          _pass = _Pass.joints;
          _gatherLoop(
            ai,
            sk,
            frame,
            layer,
            stem,
            agentDrops,
            moverDrops,
            _poseOrder(ai, sk, stem),
          );
          _pass = _Pass.nonJoints;
          _gatherLoop(
            ai,
            sk,
            frame,
            layer,
            stem,
            agentDrops,
            moverDrops,
            _indexOrder(ai),
          );
        } finally {
          _pass = _Pass.all;
        }
    }
    return layer;
  }

  /// [clip]'s joints bound to [sk] ([Clip.bind]), kept on [b] while its
  /// clip and skeleton hold.
  (List<ClipJoint>, List<ClipJoint>) _boundOf(
    ResourceBinding b,
    Clip clip,
    SkeletonData sk,
  ) {
    if (identical(b.boundClip, clip) && identical(b.boundSkeleton, sk)) {
      return b.bound! as (List<ClipJoint>, List<ClipJoint>);
    }
    final bound = clip.bind(sk, sk.indexOfFn);
    b
      ..bound = bound
      ..boundClip = clip
      ..boundSkeleton = sk;
    return bound;
  }

  /// [b]'s key search hints for its clip's bound joints [pose] and [add].
  /// Each player of a clip keeps its own, as the agents of a crowd play one
  /// clip at different times.
  Int32List _sampleHints(
    ResourceBinding b,
    List<ClipJoint> pose,
    List<ClipJoint> add,
  ) {
    final h = b.sampleHints;
    if (h != null && identical(b.sampleHintsFor, pose)) return h;
    b.sampleHintsFor = pose;
    // alloc: once per binding and bound clip
    return b.sampleHints = Int32List(2 * (pose.length + add.length));
  }

  /// [ai]'s bindings in resource order.
  List<int> _indexOrder(ChoreAgentInst ai) {
    final n = ai.bindings.length;
    var o = _indexOrders.length > n ? _indexOrders[n] : null;
    if (o == null) {
      while (_indexOrders.length <= n) {
        _indexOrders.add(null);
      }
      o = _indexOrders[n] = List<int>.generate(n, (i) => i, growable: false);
    }
    return o;
  }

  /// [ai]'s bindings in its pose mixer's order: the members of the
  /// ChoreAgentInst's SkeletonPose mixer as the mixer lists them, then the
  /// rest in resource order. The mixer's active and inactive lists decide
  /// the order equal-priority additive layers compose in (see
  /// formats/telltale/chore-mixing.md, "The list order of a mixer")
  /// [ORACLE ep105 cs_freeFalling_8].
  List<int> _poseOrder(ChoreAgentInst ai, SkeletonData? sk, String? stem) {
    final bindings = ai.bindings;
    var po = ai.poseOrder as _PoseOrder?;
    if (po == null || po.member.length != bindings.length) {
      final member = [for (final b in bindings) _isPoseMember(b, sk, stem)];
      final old = po;
      po = _PoseOrder(member);
      if (old != null) {
        // Bindings added since (none in S1's chores): the kept ones keep
        // their places, the new ones are added.
        po.active.addAll(old.active.where((i) => i < member.length));
        po.inactive.addAll(old.inactive.where((i) => i < member.length));
        for (var i = 0; i < old.member.length && i < member.length; i++) {
          po.wasActive[i] = old.wasActive[i];
          po.wasMasking[i] = old.wasMasking[i];
        }
      }
      for (var i = old?.member.length ?? 0; i < member.length; i++) {
        if (member[i]) po.inactive.insert(0, i);
      }
      ai.poseOrder = po;
    }
    // The crossings since the last mix.
    for (var i = 0; i < bindings.length; i++) {
      if (!po.member[i]) continue;
      final b = bindings[i];
      final active = b.controller.ownContribution >= 1e-5;
      final masking = b.additiveMix < 1;
      if (active != po.wasActive[i] || masking != po.wasMasking[i]) {
        po.dirty = true;
        po.wasActive[i] = active;
        po.wasMasking[i] = masking;
      }
    }
    if (po.dirty) {
      po.dirty = false;
      final work = _poseWork
        ..clear()
        ..addAll(po.active)
        ..addAll(po.inactive);
      po.active.clear();
      po.inactive.clear();
      for (var wi = 0; wi < work.length; wi++) {
        final i = work[wi];
        final b = bindings[i];
        if (b.controller.ownContribution < 1e-5) {
          po.inactive.insert(0, i);
          continue;
        }
        final p = b.controller.priority;
        var k = 0;
        while (k < po.active.length &&
            bindings[po.active[k]].controller.priority >= p) {
          k++;
        }
        po.active.insert(k, i);
      }
      final order = po.order
        ..clear()
        ..addAll(po.active);
      for (var i = 0; i < bindings.length; i++) {
        if (!po.member[i]) order.add(i);
      }
      work.clear();
    }
    return po.order;
  }

  /// Whether [b] makes an entry in its ChoreAgentInst's SkeletonPose mixer
  /// (value kind 8): a clip with joint values for the skeleton, a lip sync,
  /// a look-at, a nested chore or SkeletonPose values, unless its group
  /// mask leaves it no bone (then it isn't added at all).
  bool _isPoseMember(ResourceBinding b, SkeletonData? sk, String? stem) {
    if (sk == null) return false;
    final r = b.resource;
    if (_groupMask(r.groupInclude, sk).drop) return false;
    if (r.poses.isNotEmpty) return true;
    Clip? clip;
    switch (r.kind) {
      case ResourceKind.animation:
        if (stem != null && r.file != null) clip = _bindingClip(b, stem);
      case ResourceKind.languageRes:
        if (r.flags & 0x402 != 0 || stem == null) return false;
        final line = slice.line(r.nameCrc);
        if (line != null) clip = slice.clip(stem, '${line.clip}.anm');
      case ResourceKind.lookAt:
        return true;
      case ResourceKind.chore:
        return b.nested != null;
      default:
        return false;
    }
    if (clip == null) return false;
    final (pose, add) = clip.bind(sk, sk.indexOfFn);
    return pose.isNotEmpty || add.isNotEmpty;
  }

  /// [_gather]'s binding loop over [order] (binding indices), for the
  /// values [_pass] asks for.
  void _gatherLoop(
    ChoreAgentInst ai,
    SkeletonData? sk,
    JointValue? frame,
    _Layer layer,
    String? stem,
    bool agentDrops,
    bool moverDrops,
    List<int> order,
  ) {
    final f = _frame, jl = layer.joints;
    // Indexed, and no per-binding closures (perf: each allocated a context
    // and a closure per binding per frame).
    final bindings = ai.bindings;
    for (var oi = 0; oi < order.length; oi++) {
      final b = bindings[order[oi]];
      // A resource whose chore has not updated it yet (played after this
      // frame's chore update, e.g. a WalkAnimator idle a key callback
      // starts) adds nothing: its controller's defaults (contribution 1,
      // time 0) would pose every bone it keys [ORACLE ep107 Town Excavated
      // Dawn, townpeople_01 on Townsperson02].
      if (!b.updated) continue;
      final w = b.contribution;
      if (w < 1e-5) continue;
      final r = b.resource;
      final rc = b.controller;
      // The targeted-blocking frame wraps movers only (values pass).
      final target = _wantValues ? _target(ai, b) : null;
      // A non-additive mover value: T (this resource's), then the outer
      // frame ([_framed]).
      final gm = _groupMask(r.groupInclude, sk);
      // Non-skeletal values under a non-empty include are kept when the pref
      // is on or the receiving chore agent has mFlags & 2.
      final dropProps =
          r.groupInclude.isNotEmpty &&
          !groupFilterIncludesNonSkeleton &&
          ai.agent.flags & 2 == 0;
      Clip? clip;
      switch (r.kind) {
        case ResourceKind.animation:
          if (stem != null && r.file != null) {
            clip = _bindingClip(b, stem);
            if (clip == null) problems.add('no clip ${r.file} for $stem');
          } else if (r.file != null) {
            // A skeleton-less agent's prop clip (sidecar only).
            clip = _propClip(r.file!);
            if (clip == null) {
              problems.add('no prop clip ${r.file} for ${ai.sceneAgent}');
            }
          }
        case ResourceKind.languageRes:
          final line = slice.line(r.nameCrc);
          // Resource mFlags & 0x2 / 0x400 skip the lip-sync.
          if (r.flags & 0x402 != 0) break;
          if (line == null) {
            problems.add('no voice line ${r.nameCrc}');
          } else if (stem != null) {
            clip = slice.clip(stem, '${line.clip}.anm');
            if (clip == null) problems.add('no lipsync ${line.clip} for $stem');
          }
        case ResourceKind.lookAt:
          final la = b.lookAt;
          // A pose mixer value: solved with the poses (evaluatePoses).
          if (la == null || !_wantJoints) break;
          final spec = la.spec ??= LookAtSpec.read(r.properties, [
            for (final p in r.propertyParents) slice.prop(p) ?? const {},
          ]);
          if (spec.rotateHostNode &&
              !spec.usePrivateNode &&
              spec.targetAgent.isNotEmpty) {
            problems.add(
              'look-at on ${ai.sceneAgent}: Rotate Host Node without Use '
              'Private Node (the host joint value) is not '
              'supported; only its axis chores play',
            );
          }
          final solved = _solveLookAt(ai, sk, la, spec);
          // Rotate Host Node with Use Private Node: a Procedural_LookAt_Value
          // on the private node, qY(yawC)·qX(−pitchC) when Solve succeeds,
          // else identity (see formats/telltale/chore-mixing.md, "Rotate Host
          // Node"). Without a world (no input) nothing is posted.
          if (spec.rotateHostNode &&
              spec.usePrivateNode &&
              lookAtInput != null &&
              sk != null) {
            final j = _hostIndex(sk, spec.hostNode);
            if (j != null) {
              // In kept scratch and the evaluation's arena, which the
              // private mix reads within the pass.
              final q = _hostQ;
              if (solved && la.last != null) {
                lookAtHostRotationInto(la.last!, q);
              } else {
                q
                  ..[0] = 0.0
                  ..[1] = 0.0
                  ..[2] = 0.0
                  ..[3] = 1.0;
              }
              final v = freshJoint();
              v.rotation.setValues(q[0], q[1], q[2], q[3]);
              v.translation.setValues(0, 0, 0);
              layer
                  .privateAt(j)
                  .add(jointEntry(v, priority: rc.priority, weight: w));
            }
          }
          // Until a first solution the layer stays out (a target-less
          // look-at has no effect).
          if (la.last == null) break;
          // The value is a SkeletonPose value: only the axis chores' joints
          // reach the agent, as additive entries at this resource's priority
          // and mask.
          // By index (perf: a list of the two per look-at a frame).
          for (var ax = 0; ax < 2; ax++) {
            final axis = ax == 0 ? la.x : la.y;
            if (axis == null) continue;
            final (ci, _) = axis;
            ci.update();
            final agents = ci.agents;
            for (var ni = 0; ni < agents.length; ni++) {
              layer.addPartsAt(
                _gather(agents[ni], sk, frame: frame).parts(),
                rc.priority,
                gm,
                true,
                true,
                false,
                b.additiveMix,
                false,
                w,
              );
            }
          }
          // The two axes by index (a list of two records with boxed
          // fractions per look-at a frame; perf).
          for (var axis = 0; axis < 2; axis++) {
            final src = axis == 0 ? la.xSource : la.ySource;
            final fr = axis == 0 ? la.xFraction : la.yFraction;
            final anim = src?.anim;
            if (anim == null || stem == null || sk == null || gm.drop) continue;
            final ac = _clip(stem, anim);
            if (ac == null) {
              problems.add('no look-at axis clip $anim for $stem');
              continue;
            }
            final (acPose, acAdd) = ac.bind(sk, sk.indexOfFn);
            for (var k = 0; k < 2; k++) {
              final additive = k == 1;
              // By index (perf: an iterator per axis and kind a frame).
              final joints = additive ? acAdd : acPose;
              for (var ji = 0; ji < joints.length; ji++) {
                final cj = joints[ji];
                final j = cj.joint;
                final mw = gm.weights?[j] ?? 1.0;
                if (mw <= 0) continue;
                final ew = w * mw;
                f.addEntry(
                  jl,
                  j,
                  ac.sampleJointSlot(cj, fr * ac.length, additive, f),
                  rc.priority,
                  ew,
                  b.additiveMix,
                  additive,
                  ew,
                );
              }
            }
          }
        case ResourceKind.chore:
          final n = b.nested;
          if (n != null) {
            final masks =
                _wantJoints &&
                sk != null &&
                !gm.drop &&
                b.additiveMix < 1 - 1e-6;
            final covered = masks ? <JointLayer>[] : null;
            final nAgents = n.agents;
            for (var nk = 0; nk < nAgents.length; nk++) {
              final nai = nAgents[nk];
              final parts = _gather(
                nai,
                sk,
                frame: ChoreEngine._composeOrNull(frame, target),
              ).parts();
              covered?.add(parts.joints);
              // The nested mixer's entry masks lower additive layers at its
              // resource controller's contribution (the mask scale w): a
              // fading nested chore lets the look-at under it through as it
              // fades [ORACLE ep102 cs_potionOfSwiftness_3]. The nested
              // chore's 0x400000 values (clip Location Info) go with its
              // movers (dropLocation): skM5_action_reubenRidesOnHorseExcited's
              // attach to "Horse" under the biome montage's mFlags-1 resource.
              final drops = r.flags & 1 != 0 || agentDrops;
              layer.addPartsAt(
                parts,
                rc.priority,
                gm,
                drops || moverDrops,
                dropProps,
                drops,
                b.additiveMix,
                false,
                w,
              );
            }
            // A nested chore whose `additive` curve is above 0 masks the
            // lower groups' additive layers on every bone its group mask
            // reaches, as a clip resource does: the bones its values don't
            // cover get an additive identity entry carrying the mask (mask ·
            // controller contribution) [ORACLE ep107 BadlandsTownConstruct
            // struggle_yankHeartSecondTime_3].
            if (covered != null) {
              final weights = gm.weights;
              final am = b.additiveMix;
              for (var j = 0; j < sk!.joints.length; j++) {
                if (_covers(covered, j)) continue;
                final mw = weights?[j] ?? 1.0;
                if (mw < 1e-5) continue;
                final f = _frame;
                f.addEntry(
                  layer.joints,
                  j,
                  f.load(ChoreEngine._maskIdentity),
                  rc.priority,
                  mw,
                  am,
                  true,
                  mw * w,
                );
              }
            }
          }
        default:
      }
      if (clip != null) {
        // Resource mFlags & 0x10000 mirrors the clip's skeletal values: each
        // joint's value goes to its mMirrorBoneIndex joint, reflected in
        // stored space; the bone mask applies at that joint (see
        // formats/telltale/visual/animation.md, "Mirroring").
        final mirror = r.flags & 0x10000 != 0 ? sk?.mirror : null;
        if (r.flags & 0x10000 != 0 && sk != null && mirror == null) {
          problems.add(
            'mirrored resource ${r.file ?? r.nameCrc} played unmirrored',
          );
        }
        if (_wantJoints && !gm.drop && sk != null) {
          final (clipPose, clipAdd) = _boundOf(b, clip, sk);
          final weights = gm.weights;
          final t = b.time, pri = rc.priority, am = b.additiveMix;
          final hints = _sampleHints(b, clipPose, clipAdd);
          for (var k = 0; k < 2; k++) {
            final additive = k == 1;
            final cjs = additive ? clipAdd : clipPose;
            final h0 = additive ? 2 * clipPose.length : 0;
            for (var i = 0; i < cjs.length; i++) {
              final cj = cjs[i];
              var j = cj.joint;
              final int slot;
              if (mirror != null && cj.mirrors) {
                j = mirror[j];
                // −1: no mirror bone in this skeleton, the value is dropped.
                if (j < 0 || j >= sk.joints.length) continue;
                final v = clip.sampleMirrored(
                  cj.name,
                  sk.joints[j].name,
                  t,
                  additive: additive,
                );
                if (v == null) continue;
                final mw = weights?[j] ?? 1.0;
                if (mw <= 0) continue;
                slot = f.load(v);
              } else {
                final mw = weights?[j] ?? 1.0;
                if (mw <= 0) continue;
                slot = clip.sampleJointSlot(
                  cj,
                  t,
                  additive,
                  f,
                  hints,
                  h0 + 2 * i,
                );
              }
              final ew = w * (weights?[j] ?? 1.0);
              f.addEntry(jl, j, slot, pri, ew, am, additive, ew);
            }
          }
          // A resource whose `additive` curve is above 0 masks the lower
          // groups' additive layers on every bone its group mask reaches,
          // not only on the bones its clip animates: w[bone] = bone mask ·
          // contribution · wParent (see formats/telltale/chore-mixing.md,
          // "Additive masks") [ORACLE ep105 use_reggie_5]. The bones the
          // clip lacks get an additive identity entry that only carries the
          // mask.
          if (am < 1 - 1e-6 && w >= 1e-5) {
            final animated = _animatedJoints(clip, sk, clipPose, clipAdd);
            for (var j = 0; j < sk.joints.length; j++) {
              if (animated[j]) continue;
              final mw = weights?[j] ?? 1.0;
              if (mw <= 0) continue;
              final ew = w * mw;
              f.addEntry(
                jl,
                j,
                f.load(ChoreEngine._maskIdentity),
                pri,
                ew,
                am,
                true,
                ew,
              );
            }
          }
        }
        if (_wantValues && !dropProps) {
          final cs = clip.propertyList;
          for (var ci = 0; ci < cs.length; ci++) {
            final c = cs[ci];
            if (c.disabled || c.kind != _kindProperty) continue;
            // Resource or chore-agent mFlags & 1 drops the values flagged
            // 0x400000 (clip `Scene: Location Info` keys) with the kind-4
            // ones: the biome montage riders' idle clips key an attach to
            // "skM5_horse", which their resources (mFlags 1) never apply.
            if (c.flags & 0x400000 != 0 && (agentDrops || r.flags & 1 != 0)) {
              continue;
            }
            layer.prop(
              _name(c),
              c,
              b.time,
              rc.priority,
              w,
              b.additiveMix,
              // 0x400000: each LocationInfo key's agent name resolves up the
              // remap chain.
              engine: this,
              resolveIn: c.flags & 0x400000 != 0 ? ai : null,
            );
          }
        }
        // Clip movers reach the Mover unless the resource or the chore agent
        // has mFlags & 1. Additive ones are composed onto the anchor;
        // non-additive ones are absolute in the parent's space, wrapped by
        // the resource's targeted-blocking T when it applies (T ∘ clip,
        // the BlockingValue), with the clip's weight.
        if (_wantValues && r.flags & 1 == 0 && !moverDrops) {
          final clipMovers = clip.movers;
          for (var ck = 0; ck < clipMovers.length; ck++) {
            final c = clipMovers[ck];
            if (c.disabled || c.kind != _kindMover) continue;
            // relativeNode (or any kind-4 value of a relative resource) is
            // the Mover's velocity, never absolute. A paused
            // controller pushes nothing (see [_pausedChain]).
            if (ChoreEngine._isRelativeNode(c) || r.flags & 0x20000 != 0) {
              if (ChoreEngine._pausedChain(rc)) continue;
              if (c.transformInto(b.time, ChoreEngine._trs)) {
                layer.relative.add(
                  jointEntry(
                    ChoreEngine._jointOf(ChoreEngine._trs),
                    priority: rc.priority,
                    weight: w,
                    additiveMix: b.additiveMix,
                    additive: c.additive,
                  ),
                );
              }
              continue;
            }
            final to = ChoreEngine._isTransient(c)
                ? layer.transient
                : layer.mover;
            if (!c.additive) {
              if (c.transformInto(b.time, ChoreEngine._trs)) {
                var value = ChoreEngine._compose(
                  target,
                  ChoreEngine._jointOf(ChoreEngine._trs),
                );
                // Minecraft2.exe mirrors a mirrored resource's (mFlags &
                // 0x10000) absolute mover too, after its targeted blocking:
                // the editor bakes T for the mirrored result. Without a T of
                // its own, a resource of a nested chore whose resource has
                // one is mirrored inside that T (T ∘ mirrored clip: Ep205's
                // grab in amb_dive_1); one with no T at all stays
                // unmirrored (formats/s2/chores.md, "Mirrored movers").
                if (rules.mirroredAbsoluteMovers &&
                    r.flags & 0x10000 != 0 &&
                    (target != null || frame != null)) {
                  value = mirrorStored(value);
                }
                to.add(
                  jointEntry(
                    ChoreEngine._compose(frame, value),
                    priority: rc.priority,
                    weight: w,
                    // In Minecraft2.exe a clip's absolute mover masks the
                    // lower priorities' additive movers by its resource's
                    // `additive` curve, as a pose entry masks additive
                    // layers (EngineRules.moverAdditiveMasks).
                    additiveMix: rules.moverAdditiveMasks ? b.additiveMix : 1,
                  ),
                );
              }
              continue;
            }
            if (c.transformInto(b.time, ChoreEngine._trs)) {
              to.add(
                jointEntry(
                  ChoreEngine._jointOf(ChoreEngine._trs),
                  priority: rc.priority,
                  weight: w,
                  additiveMix: b.additiveMix,
                  additive: true,
                ),
              );
            }
          }
        }
      }
      // The control animation's own values, routed by value kind: kind 4 is
      // the mover, kind 5 a property; Time/contribution/additive, kind-7
      // targeted absoluteNode and audio parameters (33+) never reach the
      // agent; disabled values are parked (see
      // formats/telltale/chore-values.md, "Value kinds").
      final cs = _wantValues ? r.controlList : const <Control>[];
      for (var ci = 0; ci < cs.length; ci++) {
        final c = cs[ci];
        if (c.disabled || c.values.isEmpty) continue;
        switch (c.kind) {
          case _kindMover:
            // Resource or chore-agent mFlags & 1 drops kind 4.
            if (moverDrops || r.flags & 1 != 0) break;
            // A relative resource's kind-4 values (controller 0x10000000,
            // from mFlags & 0x20000) and relativeNode go to the Mover's
            // velocity mixer +0x78.
            if (ChoreEngine._isRelativeNode(c) || r.flags & 0x20000 != 0) {
              if (ChoreEngine._pausedChain(rc)) break;
              if (c.transformInto(b.time, ChoreEngine._trs)) {
                layer.relative.add(
                  jointEntry(
                    ChoreEngine._jointOf(ChoreEngine._trs),
                    priority: rc.priority,
                    weight: w,
                    additiveMix: b.additiveMix,
                    additive: c.additive,
                  ),
                );
              }
              break;
            }
            // Flag 0x100000: the transient mixer +0x74.
            if (c.transformInto(b.time, ChoreEngine._trs)) {
              (ChoreEngine._isTransient(c) ? layer.transient : layer.mover).add(
                jointEntry(
                  ChoreEngine._framed(
                    frame,
                    target,
                    ChoreEngine._jointOf(ChoreEngine._trs),
                  ),
                  priority: rc.priority,
                  weight: w,
                ),
              );
            }
          case >= _kindTextureFirst && <= _kindTextureLast:
            // AddAnimation passes them on when the agent has a render
            // object, whatever the resource's flags.
            layer.texture(c, b.time, rc.priority, w, b.additiveMix);
          case _kindProperty when !dropProps:
            // mFlags & 1 drops 0x400000 values too.
            if (c.flags & 0x400000 != 0 && (agentDrops || r.flags & 1 != 0)) {
              break;
            }
            // A control-animation LocationInfo key flagged 0x400000 names
            // its agent through the remap chain too, as a clip's does (the
            // flag is the value's): CombatZombieAI's skM1_action_zombieDies
            // keys fx_smokePuffDeathEmitter to "default", the dying zombie.
            layer.prop(
              _name(c),
              c,
              b.time,
              rc.priority,
              w,
              b.additiveMix,
              engine: this,
              resolveIn: c.flags & 0x400000 != 0 ? ai : null,
            );
          default:
        }
      }
      // CompressedPathBlockingValues (kind 4 `pathDistanceNode`, the
      // editor's walk paths): their own per-name mixer, which meets the
      // absoluteNode mixer in the Mover at the chore's priority. Dropped
      // with the other kind-4 values on resource or chore-agent mFlags & 1;
      // never wrapped by targeted blocking (it wraps absoluteNode only).
      // Parked when disabled.
      if (_wantValues && r.flags & 1 == 0 && !moverDrops) {
        final rPaths = r.paths;
        for (var pk = 0; pk < rPaths.length; pk++) {
          final p = rPaths[pk];
          if (p.disabled || p.isEmpty) continue;
          final v = _path(ai, b, p);
          if (v == null) continue;
          // Flag 0x100000 routes it to the transient mixer (no S1 walk path
          // has it).
          (p.flags & 0x100000 != 0 ? layer.transient : layer.path).add(
            jointEntry(v, priority: rc.priority, weight: w),
          );
        }
      }
      // Kind-8 SkeletonPoseValues (the chore editor's bone poses on blocking
      // resources): evaluated at the resource time, each bone into the
      // skeleton pose mixer like a clip's pose value, at this resource's
      // priority and contribution × group mask. Bones the skeleton lacks are
      // skipped. A mirrored resource (mFlags & 0x10000; none in S1) maps each
      // bone to its mMirrorBoneIndex joint and reflects the stored value
      // (see formats/telltale/chore-values.md, "Chore `SkeletonPoseValue`").
      if (_wantJoints && sk != null && !gm.drop) {
        final rPoses = r.poses;
        for (var qk = 0; qk < rPoses.length; qk++) {
          final p = rPoses[qk];
          if (p.disabled) continue;
          final mirror = r.flags & 0x10000 != 0 ? sk.mirror : null;
          if (r.flags & 0x10000 != 0 && mirror == null) {
            problems.add(
              'mirrored SkeletonPose ${r.nameCrc} played unmirrored',
            );
          }
          final vals = p.sample(b.time);
          if (vals == null) continue;
          final pBones = p.bones;
          for (var i = 0; i < pBones.length; i++) {
            final bone = pBones[i];
            var j = sk.indexOfSymbol(bone.crc);
            if (j == null) continue;
            var homogeneous = bone.homogeneous;
            if (mirror != null) {
              j = mirror[j];
              if (j < 0 || j >= sk.joints.length) continue;
              // SetHomogeneous goes by bone name, so the joint written takes
              // the flag of the entry naming it, if any. (A loop, not `every`
              // with a closure: one capturing [sk] made every call of this
              // method allocate a context; perf.)
              homogeneous = true;
              for (var bk = 0; bk < pBones.length; bk++) {
                final o = pBones[bk];
                if (!o.homogeneous && sk.indexOfSymbol(o.crc) == j) {
                  homogeneous = false;
                  break;
                }
              }
            }
            final mw = gm.weights?[j] ?? 1.0;
            if (mw <= 0) continue;
            final v = vals[i];
            // In kept scratch, loaded into the frame's slot (perf: a
            // quaternion, vectors and a value per bone a frame).
            final q = _poseQ
              ..setValues(
                v.rotation[0],
                v.rotation[1],
                v.rotation[2],
                v.rotation[3],
              );
            final ts = _poseT
              ..setValues(v.translation[0], v.translation[1], v.translation[2]);
            if (mirror != null) {
              // mirrorStored in the scratch.
              q.setValues(q.x, -q.y, -q.z, q.w);
              ts.setValues(-ts.x, ts.y, ts.z);
            }
            final Vector3 t;
            if (p.additive) {
              // Stored-space delta: JointOps scales and applies it.
              t = ts;
            } else if (homogeneous) {
              // localT = R·(S·Ts), localQ = Qs (see
              // formats/telltale/visual/animation.md, "Homogeneous values").
              final ops = sk.jointOps[j];
              final scaled = _poseS
                ..setFrom(ts)
                ..scale(ops.scale);
              t = ops.adjust == null
                  ? scaled
                  : JointOps.rotateInto(_poseR, ops.adjust!, scaled);
            } else {
              // Non-homogeneous: T = A ⊙ Ts; no S1 chore bone uses it
              // (337/337 carry 0x200).
              final a = sk.joints[j].animTranslationScale;
              t = _poseS..setValues(ts.x * a.x, ts.y * a.y, ts.z * a.z);
            }
            f.addEntry(
              jl,
              j,
              f.loadParts(q, t),
              rc.priority,
              w * mw,
              b.additiveMix,
              p.additive,
              w * mw,
            );
          }
        }
      }
    }
  }
}

/// Whether a layer of [covered] has joint [j] (a loop: a closure per joint
/// gave each a context; perf).
bool _covers(List<JointLayer> covered, int j) {
  for (var i = 0; i < covered.length; i++) {
    if (covered[i].has(j)) return true;
  }
  return false;
}

/// A Rotate Host Node value's rotation ([_ChoreGather._gatherLoop]).
final _hostQ = Float64List(4);

/// The skeleton pose values' scratch ([_ChoreGather._gatherLoop]).
final _poseQ = Quaternion(0, 0, 0, 1);
final _poseT = Vector3.zero(), _poseS = Vector3.zero(), _poseR = Vector3.zero();
