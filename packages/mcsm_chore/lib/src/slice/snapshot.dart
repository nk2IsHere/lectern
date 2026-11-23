// Snapshot codecs for the chore engine's state (see formats/port/snapshot.md):
// controllers, playing chores and their agent instances and resource
// bindings, look-at axes, agent states and poses, clip layers, and references
// into the slice's data (chores, resources, agents, clips, skeletons, manifest
// entries), which the reader finds in its own slice.
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart';

import '../clip/clip.dart';
import '../engine/chore_inst.dart';
import '../engine/controller.dart';
import '../engine/engine.dart';
import '../mix/location_info.dart';
import '../mix/lookat.dart';
import '../mix/mixer.dart';
import '../model/model.dart';
import 'slice_index.dart';

SliceIndex _sliceW(SnapWriter w) => w.env[SliceIndex]! as SliceIndex;
SliceIndex _sliceR(SnapReader r) => r.env[SliceIndex]! as SliceIndex;

/// Adds the chore codecs to [reg].
void registerChoreSnap(SnapRegistry reg) {
  snapListKind<JointValue>();
  snapListKind<JointValue?>();
  snapMapKind<String, JointValue>();
  snapConstMapKind(const <String, JointValue>{});
  registerEngineSnap(reg);
  registerMixerSnap(reg);
  reg
    ..codec<Quaternion>(
      'vm.Quaternion',
      writeNew: (w, o) {
        w
          ..f64(o.x)
          ..f64(o.y)
          ..f64(o.z)
          ..f64(o.w);
      },
      make: (r) => Quaternion(r.f64(), r.f64(), r.f64(), r.f64()),
    )
    ..codec<Vector3>(
      'vm.Vector3',
      writeNew: (w, o) {
        w
          ..f64(o.x)
          ..f64(o.y)
          ..f64(o.z);
      },
      make: (r) => Vector3(r.f64(), r.f64(), r.f64()),
    )
    ..codec<Controller>(
      'chore.Controller',
      writeNew: (w, o) => w.ref(o.parent),
      make: (r) => Controller.snapNew(r.ref<Controller?>()),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<ChoreInst>(
      'chore.Inst',
      writeNew: (w, o) {
        w
          ..ref(o.data)
          ..ref(o.controller)
          ..ref(o.parent)
          ..uint(o.snapDepth);
      },
      make: (r) => ChoreInst.snapNew(
        r.ref<ChoreData>(),
        r.ref<Controller>(),
        r.ref<ChoreInst?>(),
        r.uint(),
      ),
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<ChoreAgentInst>(
      'chore.AgentInst',
      writeNew: (w, o) {
        w.ref(o.inst);
        final i = o.inst.data.agents.indexOf(o.agent);
        if (i < 0) throw SnapError('an agent instance of no agent');
        w.uint(i);
        w.str(o.sceneAgent);
      },
      make: (r) {
        final inst = r.ref<ChoreInst>();
        return ChoreAgentInst(inst, inst.data.agents[r.uint()], r.str());
      },
      write: (w, o) {
        w.list(o.bindings, w.ref);
        w.ref(o.attach);
        ChoreEngine.snapWritePoseOrder(w, o.poseOrder);
      },
      read: (r, o) {
        r.listInto(o.bindings, r.ref<ResourceBinding>);
        o.attach = r.ref<LocationInfo?>();
        o.poseOrder = ChoreEngine.snapReadPoseOrder(r);
      },
    )
    ..codec<ResourceBinding>(
      'chore.Binding',
      writeNew: (w, o) {
        w.ref(o.agentInst);
        w.uint(o.index);
        w.ref(o.controller);
      },
      make: (r) {
        final ai = r.ref<ChoreAgentInst>();
        final i = r.uint();
        return ResourceBinding(
          ai,
          ai.inst.data.resources[i],
          i,
          r.ref<Controller>(),
        );
      },
      write: (w, o) {
        w
          ..ref(o.nested)
          ..ref(o.lookAt)
          ..f64(o.choreTime)
          ..boolean(o.updated);
      },
      read: (r, o) {
        o
          ..nested = r.ref<ChoreInst?>()
          ..lookAt = r.ref<LookAtAxes?>()
          ..choreTime = r.f64()
          ..updated = r.boolean();
      },
    )
    ..codec<LookAtAxes>(
      'chore.LookAtAxes',
      writeNew: (w, o) {
        w.ref(o.xSource);
        w.ref(o.ySource);
        for (final a in [o.x, o.y]) {
          w.boolean(a != null);
          if (a != null) {
            w.ref(a.$1);
            w.ref(a.$2);
          }
        }
      },
      make: (r) {
        final xs = r.ref<AxisSource?>(), ys = r.ref<AxisSource?>();
        (ChoreInst, Controller)? axis() =>
            r.boolean() ? (r.ref<ChoreInst>(), r.ref<Controller>()) : null;
        final x = axis(), y = axis();
        return LookAtAxes(xs, ys, x, y);
      },
      write: (w, o) {
        w
          ..ref(o.spec)
          ..ref(o.last)
          ..f64(o.xFraction)
          ..f64(o.yFraction)
          ..boolean(o.targetMissing);
      },
      read: (r, o) {
        o
          ..spec = r.ref<LookAtSpec?>()
          ..last = r.ref<LookAtSolution?>()
          ..xFraction = r.f64()
          ..yFraction = r.f64()
          ..targetMissing = r.boolean();
      },
    )
    ..codec<AxisSource>(
      'chore.AxisSource',
      writeNew: (w, o) {
        w.strOrNull(o.chore);
        w.strOrNull(o.anim);
      },
      make: (r) => AxisSource(chore: r.strOrNull(), anim: r.strOrNull()),
    )
    ..codec<LookAtSolution>(
      'chore.LookAtSolution',
      writeNew: (w, o) {
        for (final v in [o.yaw, o.pitch, o.yawC, o.pitchC, o.x, o.y]) {
          w.f64(v);
        }
      },
      make: (r) =>
          LookAtSolution(r.f64(), r.f64(), r.f64(), r.f64(), r.f64(), r.f64()),
    )
    ..codec<LookAtConstraint>(
      'chore.LookAtConstraint',
      writeNew: (w, o) {
        for (final v in [
          o.maxLR,
          o.minLR,
          o.maxUp,
          o.minUp,
          o.lrOffset,
          o.udOffset,
        ]) {
          w.f64(v);
        }
      },
      make: (r) => LookAtConstraint(
        maxLR: r.f64(),
        minLR: r.f64(),
        maxUp: r.f64(),
        minUp: r.f64(),
        lrOffset: r.f64(),
        udOffset: r.f64(),
      ),
    )
    ..codec<LookAtSpec>(
      'chore.LookAtSpec',
      writeNew: (w, o) {
        w
          ..str(o.hostNode)
          ..str(o.targetAgent)
          ..str(o.targetNode)
          ..ref(o.snapOffset)
          ..int_(o.stage)
          ..list(o.constraints, w.ref)
          ..f64(o.maxPerSecond)
          ..boolean(o.rotateHostNode)
          ..boolean(o.usePrivateNode)
          ..ref(o.xAxis)
          ..ref(o.yAxis);
      },
      make: (r) => LookAtSpec(
        hostNode: r.str(),
        targetAgent: r.str(),
        targetNode: r.str(),
        targetOffset: r.ref<Vector3?>(),
        stage: r.int_(),
        constraints: r.list(r.ref<LookAtConstraint>),
        maxPerSecond: r.f64(),
        rotateHostNode: r.boolean(),
        usePrivateNode: r.boolean(),
        xAxis: r.ref<AxisSource?>(),
        yAxis: r.ref<AxisSource?>(),
      ),
    )
    ..codec<LocationInfo>(
      'chore.LocationInfo',
      writeNew: (w, o) {
        w
          ..str(o.agent)
          ..str(o.node)
          ..value(o.rotation)
          ..value(o.translation);
      },
      make: (r) => LocationInfo(
        r.str(),
        r.str(),
        r.value()! as List<double>,
        r.value()! as List<double>,
      ),
    )
    ..codec<AgentState>(
      'chore.AgentState',
      writeNew: (w, o) {
        w
          ..ref(o.pose)
          ..value(o.properties)
          ..ref(o.mover)
          ..f64(o.moverWeight)
          ..ref(o.moverAdditive)
          ..ref(o.absolutePose)
          ..value(o.transientProperties)
          ..ref(o.relative)
          ..f64(o.relativeWeight)
          ..ref(o.moverTransient)
          ..f64(o.moverTransientWeight)
          ..ref(o.moverTransientAdditive);
      },
      make: (r) => AgentState(
        r.ref<Map<String, JointValue>>(),
        r.ref<Map<String, Object?>>(),
        r.ref<JointValue?>(),
        r.f64(),
        r.ref<JointValue?>(),
        r.ref<Map<String, JointValue>>(),
        r.ref<Map<String, Object?>>(),
        r.ref<JointValue?>(),
        r.f64(),
        r.ref<JointValue?>(),
        r.f64(),
        r.ref<JointValue?>(),
      ),
    )
    ..codec<ClipLayer>(
      'chore.ClipLayer',
      writeNew: (w, o) {
        w
          ..str(o.agent)
          ..str(o.anm)
          ..ref(o.controller)
          ..boolean(o.mover)
          ..boolean(o.owned)
          ..strOrNull(o.scene);
        // A blend layer (no clip name of its own; S2 only, so S1's bytes
        // stay as they were) carries its entries.
        if (o.anm.isEmpty) {
          w.list(o.blend ?? const <(String, Controller)>[], (e) {
            w
              ..str(e.$1)
              ..ref(e.$2);
          });
        }
      },
      make: (r) {
        final agent = r.str(), anm = r.str();
        final c = r.ref<Controller>();
        final mover = r.boolean(), owned = r.boolean();
        final scene = r.strOrNull();
        return ClipLayer(
          agent,
          anm,
          c,
          mover: mover,
          owned: owned,
          scene: scene,
          blend: anm.isEmpty
              ? r.list(() => (r.str(), r.ref<Controller>()))
              : null,
        );
      },
    )
    // --- the slice's data, by reference --------------------------------
    ..codec<ChoreData>(
      'chore.Data',
      writeNew: (w, o) {
        final key = _sliceW(w).snapKeyOfChore(o);
        if (key != null) {
          w.byte(0);
          w.str(key);
          return;
        }
        final owner = o.owner;
        if (owner == null) {
          throw SnapError('a chore the slice doesn\'t hold: ${o.name}');
        }
        final i = owner.resources.indexWhere(
          (x) => identical(x.embeddedChore, o),
        );
        w.byte(1);
        w.ref(owner);
        w.uint(i);
      },
      make: (r) {
        if (r.byte() == 0) {
          final key = r.str();
          final c = _sliceR(r).cachedChore(key) ?? _sliceR(r).chore(key);
          if (c == null) throw SnapError('chore $key is not in the slice');
          return c;
        }
        final owner = r.ref<ChoreData>();
        return owner.resources[r.uint()].embeddedChore!;
      },
    )
    ..codec<ResourceData>(
      'chore.Resource',
      writeNew: (w, o) =>
          throw SnapError('a chore resource outside its binding'),
    )
    ..codec<AgentData>(
      'chore.Agent',
      writeNew: (w, o) => throw SnapError('a chore agent outside its instance'),
    )
    ..codec<Clip>(
      'chore.Clip',
      writeNew: (w, o) {
        final key = _sliceW(w).snapKeyOfClip(o);
        if (key == null) throw SnapError('a clip the slice doesn\'t hold');
        w.str(key);
      },
      make: (r) {
        final key = r.str();
        return _sliceR(r).snapClip(key) ??
            (throw SnapError('clip $key is not in the slice'));
      },
    )
    ..codec<SkeletonData>(
      'chore.Skeleton',
      writeNew: (w, o) {
        final key = _sliceW(w).snapKeyOfSkeleton(o);
        if (key == null) {
          throw SnapError('a skeleton the slice doesn\'t hold');
        }
        w.str(key);
      },
      make: (r) {
        final key = r.str();
        return _sliceR(r).skeleton(key) ??
            (throw SnapError('skeleton $key is not in the slice'));
      },
    )
    ..codec<SliceAgent>(
      'chore.SliceAgent',
      writeNew: (w, o) {
        if (o.index < 0) throw SnapError('a manifest entry with no index');
        w.uint(o.index);
      },
      make: (r) => _sliceR(r).agentAt(r.uint()),
    );
}
