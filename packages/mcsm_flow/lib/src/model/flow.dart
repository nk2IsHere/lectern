// A converted dialog (`flows/<dlog>.flow.json`, docs/formats/port/flow.md).

import 'ids.dart';
import 'nodes.dart';
import 'props.dart';

/// A `DlgFolder`: its children are the chain heads of the dialog's starts.
final class FlowFolder {
  const FlowFolder({
    required this.id,
    required this.name,
    required this.props,
    required this.children,
    required this.taskId,
    required this.prodReportProps,
  });

  final int id;
  final FlowSym name;
  final FlowObjectProps props;
  final List<FlowChild> children;
  final int taskId;
  final FlowPropertySet prodReportProps;

  factory FlowFolder.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowFolder(
      id: idFromJson(m['id']),
      name: FlowSym.fromJson(m['name']),
      props: FlowObjectProps.fromJson(m['props']),
      children: [for (final c in m['children'] as List) FlowChild.fromJson(c)],
      taskId: m['taskId'] as int,
      prodReportProps: FlowPropertySet.fromJson(m['prodReportProps']),
    );
  }

  Map<String, Object?> toJson() => {
    'id': idToJson(id),
    'name': name.toJson(),
    'props': props.toJson(),
    'children': [for (final c in children) c.toJson()],
    'taskId': taskId,
    'prodReportProps': prodReportProps.toJson(),
  };
}

/// One dialog: the `Dlg` header, its folders and its nodes in dlog order.
final class FlowDoc {
  FlowDoc({
    required this.dlog,
    required this.id,
    required this.version,
    required this.defaultFolder,
    required this.projectId,
    required this.resourceLocation,
    required this.chronology,
    required this.flags,
    required this.hasToolOnlyData,
    required this.toolFlag,
    required this.taskId,
    required this.prodReportProps,
    required this.extra,
    required this.folders,
    required this.nodes,
  });

  static const format = 'mcsm.flow/1';

  /// `mName`, the resource name (e.g. `env_forestTreehouse.dlog`).
  final String dlog;
  final int id, version, defaultFolder, projectId, chronology, flags, taskId;
  final FlowSym resourceLocation;
  final bool hasToolOnlyData;

  /// The trailing tool flag, when the file has it.
  final bool? toolFlag;
  final FlowPropertySet prodReportProps;

  /// `mLangDB`, `mDependencies`, `mJiraRecordManager` (typed mirror JSON).
  final Map<String, Object?> extra;
  final List<FlowFolder> folders;
  final List<FlowNode> nodes;

  late final Map<int, FlowNode> _byId = {for (final n in nodes) n.id: n};
  late final Map<int, List<FlowNode>> _byName = () {
    final m = <int, List<FlowNode>>{};
    for (final n in nodes) {
      if (n.name.crc != 0) (m[n.name.crc] ??= []).add(n);
    }
    return m;
  }();

  FlowNode? node(int id) => _byId[id];

  /// The nodes named [crc], in dlog order (the zero name is not indexed).
  List<FlowNode> nodesNamed(int crc) => _byName[crc] ?? const [];

  factory FlowDoc.fromJson(Map<String, Object?> j) {
    if (j['format'] != format) {
      throw FormatException('not a $format document (format: ${j['format']})');
    }
    T at<T>(String path, T Function() read) {
      try {
        return read();
      } on FormatException catch (e) {
        throw FormatException('$path: ${e.message}');
      } on TypeError catch (e) {
        throw FormatException('$path: $e');
      }
    }

    final folders = [
      for (final (i, f) in (j['folders'] as List? ?? const []).indexed)
        at('folders[$i]', () => FlowFolder.fromJson(f)),
    ];
    final nodes = [
      for (final (i, n) in (j['nodes'] as List? ?? const []).indexed)
        at('nodes[$i]', () => FlowNode.fromJson(n)),
    ];
    return at(
      'header',
      () => FlowDoc(
        dlog: j['dlog'] as String,
        id: idFromJson(j['id']),
        version: j['version'] as int,
        defaultFolder: idFromJson(j['defaultFolder']),
        projectId: j['projectId'] as int,
        resourceLocation: FlowSym.fromJson(j['resourceLocation']),
        chronology: j['chronology'] as int,
        flags: j['flags'] as int,
        hasToolOnlyData: j['hasToolOnlyData'] as bool,
        toolFlag: j['toolFlag'] as bool?,
        taskId: j['taskId'] as int,
        prodReportProps: FlowPropertySet.fromJson(j['prodReportProps']),
        extra: (j['extra'] as Map).cast<String, Object?>(),
        folders: folders,
        nodes: nodes,
      ),
    );
  }

  Map<String, Object?> toJson() => {
    'format': format,
    'dlog': dlog,
    'id': idToJson(id),
    'version': version,
    'defaultFolder': idToJson(defaultFolder),
    'projectId': projectId,
    'resourceLocation': resourceLocation.toJson(),
    'chronology': chronology,
    'flags': flags,
    'hasToolOnlyData': hasToolOnlyData,
    if (toolFlag != null) 'toolFlag': toolFlag,
    'taskId': taskId,
    'prodReportProps': prodReportProps.toJson(),
    'extra': extra,
    'folders': [for (final f in folders) f.toJson()],
    'nodes': [for (final n in nodes) n.toJson()],
  };
}
