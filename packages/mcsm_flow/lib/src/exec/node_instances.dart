// DlgNodeInstance<Kind> (see formats/telltale/dialog-runtime.md, "Node kinds").
import 'package:prismarine_snap/prismarine_snap.dart';

import '../model/flow.dart';
import '../model/ids.dart';
import '../model/nodes.dart';
import '../model/props.dart';
import 'callbacks.dart';
import 'choices.dart';
import 'commands.dart';
import 'conditions.dart';
import 'host.dart';
import 'instance.dart';
import 'manager.dart';
import 'snap_refs.dart';
import 'state.dart';

part 'nodes/node_instance.dart';
part 'nodes/node_instances_snap.dart';
part 'nodes/node_parallel.dart';
part 'nodes/node_sequence.dart';
part 'nodes/nodes_branch.dart';
part 'nodes/nodes_exchange.dart';
part 'nodes/nodes_simple.dart';
