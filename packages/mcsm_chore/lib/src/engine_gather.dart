part of 'engine.dart';

extension _ChoreGather on ChoreEngine {
  _Layer _gather(ChoreAgentInst ai, SkeletonData? sk, {JointValue? frame}) {
    final layer = _layer(sk);
    final stem = slice.agent(ai.sceneAgent)?.skeleton;
    // Kind-4 values of the resource (and nested mixes) are dropped on
    // mFlags & 1 of the resource (0x569bc7) or the receiving chore agent
    // (0x7df9b1).
    final agentDrops = ai.agent.flags & 1 != 0;
    if (_wantValues) {
      final hk = _transientKeys(ai);
      if (hk.isNotEmpty) (layer.heldSets ??= []).add(hk);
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
          _poseOrder(ai, sk, stem),
        );
      case _Pass.nonJoints:
        _gatherLoop(ai, sk, frame, layer, stem, agentDrops, _indexOrder(ai));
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
            _poseOrder(ai, sk, stem),
          );
          _pass = _Pass.nonJoints;
          _gatherLoop(ai, sk, frame, layer, stem, agentDrops, _indexOrder(ai));
        } finally {
          _pass = _Pass.all;
        }
    }
    return layer;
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
  /// ChoreAgentInst's SkeletonPose mixer (one per value kind, 0x7df970 →
  /// map +0x60) as the mixer lists them, then the rest in resource order.
  ///
  /// The exe's mixer keeps an active and an inactive list (0x6b3710): a new
  /// entry goes to the head of the inactive list (0x6b3fbb–0x6b3fdc), and a
  /// contribution crossing 1e-5 (0x6b38e0), an additiveMix crossing 1
  /// (0x6b3950) or an add marks it dirty. Its next mix rebuilds: the
  /// active list, then the inactive one, walked in order; a disabled entry
  /// or one whose controller contribution is under 1e-5 goes to the head
  /// of the inactive list, the others are sorted in by priority, highest
  /// first, after the ones already there with the same priority (0x6b3680).
  /// So among equal priorities the order is when each became active, and
  /// the resources a chore adds at once go in reverse resource order. The
  /// order is what the additive layers of one priority are composed in
  /// (0x9ed610): Ep105 cs_freeFalling_8, Isa's lookRight (resource 31)
  /// goes under her two lookUpNoEyes (28, 30) [ORACLE 2026-10-29].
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
      final work = [...po.active, ...po.inactive];
      po.active.clear();
      po.inactive.clear();
      for (final i in work) {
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
      po.order = [
        ...po.active,
        for (var i = 0; i < bindings.length; i++)
          if (!po.member[i]) i,
      ];
    }
    return po.order;
  }

  /// Whether [b] makes an entry in its ChoreAgentInst's SkeletonPose mixer
  /// (0x7df970 kind 8): a clip with joint values for the skeleton, a lip
  /// sync, a look-at, a nested chore or SkeletonPose values, unless its
  /// group mask leaves it no bone (REPORT-chores: not added at all).
  bool _isPoseMember(ResourceBinding b, SkeletonData? sk, String? stem) {
    if (sk == null) return false;
    final r = b.resource;
    if (_groupMask(r.groupInclude, sk).drop) return false;
    if (r.poses.isNotEmpty) return true;
    Clip? clip;
    switch (r.kind) {
      case ResourceKind.animation:
        if (stem != null && r.file != null) clip = _clip(stem, r.file!);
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
    final (pose, add) = clip.bind(sk, sk.indexOf);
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
    List<int> order,
  ) {
    final f = _frame, jl = layer.joints;
    // Indexed, and no per-binding closures (perf4: each allocated a
    // context and a closure per binding per frame).
    final bindings = ai.bindings;
    for (var oi = 0; oi < order.length; oi++) {
      final b = bindings[order[oi]];
      // A resource whose chore has not updated it yet (played after this
      // frame's chore update, e.g. a WalkAnimator idle a key callback
      // starts) adds nothing: its curves aren't on its controller, whose
      // defaults (contribution 1, time 0) would pose every bone it keys
      // [ORACLE 2026-11-02, Wine oracle, ep107d: Ep107 Town Excavated Dawn,
      // the townpeople_01 idle the cutscenes start on Townsperson02 never
      // puts petra_headGesture_rollEyes' eye-socket keys (contribution 0
      // until 5.18 s) on her; the port mixed them at 1 in the play frame and
      // the bones held them, her irises below the whites].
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
      // is on or the receiving chore agent has mFlags & 2 (0x7e04f6).
      final dropProps =
          r.groupInclude.isNotEmpty &&
          !groupFilterIncludesNonSkeleton &&
          ai.agent.flags & 2 == 0;
      Clip? clip;
      switch (r.kind) {
        case ResourceKind.animation:
          if (stem != null && r.file != null) {
            clip = _clip(stem, r.file!);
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
          // Resource mFlags & 0x2 / 0x400 skip the lip-sync (0x627054).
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
              'Private Node (the host joint value, 0x829775) is not '
              'supported; only its axis chores play',
            );
          }
          final solved = _solveLookAt(ai, sk, la, spec);
          // Rotate Host Node with Use Private Node (AddToChoreInst
          // 0x825a94): a Procedural_LookAt_Value on the private node,
          // qY(yawC)·qX(−pitchC) when Solve succeeds, else identity
          // (0x82959f). Without a world (no input) nothing is posted.
          if (spec.rotateHostNode &&
              spec.usePrivateNode &&
              lookAtInput != null &&
              sk != null) {
            final j = _hostIndex(sk, spec.hostNode);
            if (j != null) {
              final q = solved && la.last != null
                  ? lookAtHostRotation(la.last!)
                  : const [0.0, 0.0, 0.0, 1.0];
              layer.private
                  .putIfAbsent(j, () => [])
                  .add(
                    jointEntry(
                      JointValue(
                        Quaternion(q[0], q[1], q[2], q[3]),
                        Vector3.zero(),
                      ),
                      priority: rc.priority,
                      weight: w,
                    ),
                  );
            }
          }
          // Until a first solution the layer stays out (a target-less
          // look-at has no effect).
          if (la.last == null) break;
          // The value is a SkeletonPose value: only the axis chores' joints
          // reach the agent (0x8247d0), as additive entries at this
          // resource's priority and mask.
          for (final axis in [la.x, la.y]) {
            if (axis == null) continue;
            final (ci, _) = axis;
            ci.update();
            for (final nai in ci.agents) {
              layer.addParts(
                _gather(nai, sk, frame: frame).parts(),
                priority: rc.priority,
                mask: gm,
                maskScale: w,
                dropMover: true,
                dropProps: true,
                additiveMix: b.additiveMix,
              );
            }
          }
          for (final (src, fr) in [
            (la.xSource, la.xFraction),
            (la.ySource, la.yFraction),
          ]) {
            final anim = src?.anim;
            if (anim == null || stem == null || sk == null || gm.drop) continue;
            final ac = _clip(stem, anim);
            if (ac == null) {
              problems.add('no look-at axis clip $anim for $stem');
              continue;
            }
            final (acPose, acAdd) = ac.bind(sk, sk.indexOf);
            for (var k = 0; k < 2; k++) {
              final additive = k == 1;
              for (final cj in additive ? acAdd : acPose) {
                final j = cj.joint;
                final mw = gm.weights?[j] ?? 1;
                if (mw <= 0) continue;
                final ew = w * mw;
                f.add(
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
            for (final nai in n.agents) {
              final parts = _gather(
                nai,
                sk,
                frame: ChoreEngine._composeOrNull(frame, target),
              ).parts();
              covered?.add(parts.joints);
              layer.addParts(
                parts,
                priority: rc.priority,
                mask: gm,
                // The nested mixer's entry masks lower additive layers at its
                // resource controller's contribution (0x9ed610 w): a fading
                // nested chore lets the look-at under it through as it fades
                // [ORACLE 2026-10-24: Ep102 cs_potionOfSwiftness_3, Gabriel's
                // head turns to his look-at target as the sword lunge fades].
                maskScale: w,
                dropMover: r.flags & 1 != 0 || agentDrops,
                dropProps: dropProps,
                // The nested chore's 0x400000 values (clip Location Info)
                // go with its movers (0x7df9b1): skM5_action_reubenRides
                // OnHorseExcited's attach to "Horse" under the biome
                // montage's mFlags-1 resource.
                dropLocation: r.flags & 1 != 0 || agentDrops,
                additiveMix: b.additiveMix,
              );
            }
            // A nested chore whose `additive` curve is above 0 masks the
            // lower groups' additive layers on every bone its group mask
            // reaches, as a clip resource does, not only on the bones its
            // own values animate: the bones they don't cover get an
            // additive identity entry carrying the mask (mask · ctrl
            // contribution, 0x9ed610). [ORACLE 2026-11-01, Wine oracle,
            // Ep107 BadlandsTownConstruct: under struggle_yankHeartSecond
            // Time_3's `jesse_eyes_lookAtsOff.chore` (additive 1, a face
            // clip only) killing jesse_eyes_default changes no bone of
            // Jesse (head, heel, wrist equal to 1e-6); the port let the
            // head look-at's whole-body noMask axis clips through on every
            // other bone and his feet jumped as the look-at swung (run
            // 20261101-181456 dump 12).]
            if (covered != null) {
              final weights = gm.weights;
              final am = b.additiveMix;
              for (var j = 0; j < sk!.joints.length; j++) {
                if (covered.any((c) => c.has(j))) continue;
                final mw = weights?[j] ?? 1;
                if (mw < 1e-5) continue;
                final f = _frame;
                f.add(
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
        // Resource mFlags & 0x10000 mirrors the clip's skeletal values
        // (controller bit 27, 0x6ed34e; read by 0x843910 / 0x83c6a0): each
        // joint's value goes to its mMirrorBoneIndex joint, reflected in
        // stored space; the bone mask applies at that joint (0x843600).
        final mirror = r.flags & 0x10000 != 0 ? sk?.mirror : null;
        if (r.flags & 0x10000 != 0 && sk != null && mirror == null) {
          problems.add(
            'mirrored resource ${r.file ?? r.nameCrc} played unmirrored',
          );
        }
        if (_wantJoints && !gm.drop && sk != null) {
          final (clipPose, clipAdd) = clip.bind(sk, sk.indexOf);
          final weights = gm.weights;
          final t = b.time, pri = rc.priority, am = b.additiveMix;
          for (var k = 0; k < 2; k++) {
            final additive = k == 1;
            final cjs = additive ? clipAdd : clipPose;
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
                final mw = weights?[j] ?? 1;
                if (mw <= 0) continue;
                slot = f.load(v);
              } else {
                final mw = weights?[j] ?? 1;
                if (mw <= 0) continue;
                slot = clip.sampleJointSlot(cj, t, additive, f);
              }
              final ew = w * (weights?[j] ?? 1);
              f.add(jl, j, slot, pri, ew, am, additive, ew);
            }
          }
          // A resource whose `additive` curve is above 0 masks the lower
          // groups' additive layers on every bone its group mask reaches,
          // not only on the bones its clip animates: the mask's w[bone] is
          // the bone mask · contribution · wParent (0x9e7da6–0x9e7dcc,
          // 0x9ed610). [ORACLE 2026-10-28, VM 3, Ep105 use_reggie_5: Reggie's
          // face-only style idle skM1_idle_reggieSurpriseA (petra_face_
          // moodSurpriseA.anm, additive 1) hides the guards idle's
          // skM1_mineCraftGMStandA_handToChinThinking_add on his arm; killing
          // it raises the hand to his chin.] The bones the clip lacks get an
          // additive identity entry that only carries the mask.
          if (am < 1 - 1e-6 && w >= 1e-5) {
            final animated = _animatedJoints(clip, sk, clipPose, clipAdd);
            for (var j = 0; j < sk.joints.length; j++) {
              if (animated[j]) continue;
              final mw = weights?[j] ?? 1;
              if (mw <= 0) continue;
              final ew = w * mw;
              f.add(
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
            // ones (0x569bcd, 0x7df9b1): the biome montage riders' idle
            // clips key an attach to "skM5_horse", which their resources
            // (mFlags 1) never apply.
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
              // remap chain (0x569eec, REPORT-attachments §3.4).
              engine: this,
              resolveIn: c.flags & 0x400000 != 0 ? ai : null,
            );
          }
        }
        // Clip movers reach the Mover unless the resource or the chore agent
        // has mFlags & 1. Additive ones are composed onto the anchor;
        // non-additive ones are absolute in the parent's space, wrapped by
        // the resource's targeted-blocking T when it applies (T ∘ clip,
        // BlockingValue 0x9e5110), with the clip's weight.
        if (_wantValues && r.flags & 1 == 0 && !agentDrops) {
          for (final c in clip.movers) {
            if (c.disabled || c.kind != _kindMover) continue;
            // relativeNode (or any kind-4 value of a relative resource) is
            // the Mover's velocity, never absolute (0x7da840). A paused
            // controller pushes nothing (see [_pausedChain]).
            if (ChoreEngine._isRelativeNode(c) || r.flags & 0x20000 != 0) {
              if (ChoreEngine._pausedChain(rc)) continue;
              if (c.transformAt(b.time) case final v?) {
                layer.relative.add(
                  jointEntry(
                    ChoreEngine._joint(v),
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
              if (c.transformAt(b.time) case final v?) {
                to.add(
                  jointEntry(
                    ChoreEngine._framed(frame, target, ChoreEngine._joint(v)),
                    priority: rc.priority,
                    weight: w,
                  ),
                );
              }
              continue;
            }
            if (c.transformAt(b.time) case final v?) {
              to.add(
                jointEntry(
                  ChoreEngine._joint(v),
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
      // The control animation's own values (meta-op 3 on it, 0x6ed706),
      // routed by value kind (0x7df970): kind 4 is the mover, kind 5 a
      // property; Time/contribution/additive, kind-7 targeted absoluteNode and
      // audio parameters (33+) never reach the agent; disabled values are
      // parked (0x6b3710).
      final cs = _wantValues ? r.controlList : const <Control>[];
      for (var ci = 0; ci < cs.length; ci++) {
        final c = cs[ci];
        if (c.disabled || c.values.isEmpty) continue;
        switch (c.kind) {
          case _kindMover:
            // Resource or chore-agent mFlags & 1 drops kind 4 (0x569bc7,
            // 0x7df9b1).
            if (agentDrops || r.flags & 1 != 0) break;
            // A relative resource's kind-4 values (controller 0x10000000,
            // from mFlags & 0x20000) and relativeNode go to the Mover's
            // velocity mixer +0x78 (0x7da840).
            if (ChoreEngine._isRelativeNode(c) || r.flags & 0x20000 != 0) {
              if (ChoreEngine._pausedChain(rc)) break;
              if (c.transformAt(b.time) case final v?) {
                layer.relative.add(
                  jointEntry(
                    ChoreEngine._joint(v),
                    priority: rc.priority,
                    weight: w,
                    additiveMix: b.additiveMix,
                    additive: c.additive,
                  ),
                );
              }
              break;
            }
            // Flag 0x100000: the transient mixer +0x74 (0x7da99a).
            if (c.transformAt(b.time) case final v?) {
              (ChoreEngine._isTransient(c) ? layer.transient : layer.mover).add(
                jointEntry(
                  ChoreEngine._framed(frame, target, ChoreEngine._joint(v)),
                  priority: rc.priority,
                  weight: w,
                ),
              );
            }
          case >= _kindTextureFirst && <= _kindTextureLast:
            // AddAnimation passes them on when the agent has a render
            // object (0x95fe95–0x95fec0), whatever the resource's flags.
            layer.texture(c, b.time, rc.priority, w, b.additiveMix);
          case _kindProperty when !dropProps:
            // mFlags & 1 drops 0x400000 values too (0x569bcd, 0x7df9b1).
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
      // absoluteNode mixer in the Mover at the chore's priority (0x7da8a6).
      // Dropped with the other kind-4 values on resource or chore-agent
      // mFlags & 1 (0x569bc7, 0x7df9b1); never wrapped by targeted blocking
      // (0x7e07b2 wraps absoluteNode only). Parked when disabled (0x6b3710).
      if (_wantValues && r.flags & 1 == 0 && !agentDrops) {
        for (final p in r.paths) {
          if (p.disabled || p.isEmpty) continue;
          final v = _path(ai, b, p);
          if (v == null) continue;
          // Flag 0x100000 routes it to the transient mixer (0x7da99a; no
          // S1 walk path has it).
          (p.flags & 0x100000 != 0 ? layer.transient : layer.path).add(
            jointEntry(v, priority: rc.priority, weight: w),
          );
        }
      }
      // Kind-8 SkeletonPoseValues (the chore editor's bone poses on blocking
      // resources): evaluated at the resource time (0x83c6a0), each bone
      // into the skeleton pose mixer like a clip's pose value, at this
      // resource's priority and contribution × group mask (0x7df970 kind 8
      // → 0x690db0 → 0x68e030). Bones the skeleton lacks are skipped
      // (index −1, 0x83c37c). A mirrored resource (mFlags & 0x10000; none
      // in S1) maps each bone to its mMirrorBoneIndex joint and reflects
      // the stored value (0x83c200, 0x83c310).
      if (_wantJoints && sk != null && !gm.drop) {
        for (final p in r.poses) {
          if (p.disabled) continue;
          final mirror = r.flags & 0x10000 != 0 ? sk.mirror : null;
          if (r.flags & 0x10000 != 0 && mirror == null) {
            problems.add(
              'mirrored SkeletonPose ${r.nameCrc} played unmirrored',
            );
          }
          final vals = p.sample(b.time);
          if (vals == null) continue;
          for (final (i, bone) in p.bones.indexed) {
            var j = sk.indexOfSymbol(bone.crc);
            if (j == null) continue;
            var homogeneous = bone.homogeneous;
            if (mirror != null) {
              j = mirror[j];
              if (j < 0 || j >= sk.joints.length) continue;
              // SetHomogeneous goes by bone name (0x690db0), so the joint
              // written takes the flag of the entry naming it, if any.
              // (A loop, not `every` with a closure: one capturing [sk]
              // made every call of this method allocate a context; perf4.)
              homogeneous = true;
              for (final o in p.bones) {
                if (!o.homogeneous && sk.indexOfSymbol(o.crc) == j) {
                  homogeneous = false;
                  break;
                }
              }
            }
            final mw = gm.weights?[j] ?? 1;
            if (mw <= 0) continue;
            final v = vals[i];
            var q = Quaternion(
              v.rotation[0],
              v.rotation[1],
              v.rotation[2],
              v.rotation[3],
            );
            var ts = Vector3(
              v.translation[0],
              v.translation[1],
              v.translation[2],
            );
            if (mirror != null) {
              final m = mirrorStored(JointValue(q, ts));
              q = m.rotation;
              ts = m.translation;
            }
            final JointValue jv;
            if (p.additive) {
              // Stored-space delta: JointOps scales and applies it
              // (0x83c310 additive branch, 0x68c960).
              jv = JointValue(q, ts);
            } else if (homogeneous) {
              // localT = R·(S·Ts), localQ = Qs (0x68cf70; visual.md).
              final ops = sk.jointOps[j];
              final t = ts * ops.scale;
              jv = JointValue(
                q,
                ops.adjust == null ? t : JointOps.rotate(ops.adjust!, t),
              );
            } else {
              // Non-homogeneous: T = A ⊙ Ts (0x68c790 h = false); no S1
              // chore bone (337/337 carry 0x200).
              final a = sk.joints[j].animTranslationScale;
              jv = JointValue(q, Vector3(ts.x * a.x, ts.y * a.y, ts.z * a.z));
            }
            f.add(
              jl,
              j,
              f.load(jv),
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
