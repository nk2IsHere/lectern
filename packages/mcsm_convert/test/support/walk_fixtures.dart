import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';

const remapKey = 0xd3f307f7bc0feea8;

/// PropertySet with named keys (crc64OfName) and optional raw-crc keys.
MetaPropertySet ps(
  List<String> parents,
  Map<String, (String, Object?)> keys, {
  List<(int, String, Object?)> raw = const [],
}) => MetaPropertySet(
  2,
  0x100,
  [for (final p in parents) crc64OfName(p)],
  [
    for (final e in keys.entries)
      MetaPropGroup(e.value.$1, [(crc64OfName(e.key), e.value.$2)]),
    for (final (k, t, v) in raw) MetaPropGroup(t, [(k, v)]),
  ],
);

MetaHandle h(String file) => MetaHandle(crc64OfName(file));

MetaObject loc(String attach, List<double> t) => MetaObject(
  'LocationInfo',
  fields: {
    'mAttachmentAgent': attach,
    'mAttachmentNode': MetaSymbol(attach.isEmpty ? 0 : crc64OfName(attach)),
    'mInitialLocalTransform': MetaObject(
      'Transform',
      fields: {
        'mRot': [0.0, 0.0, 0.0, 1.0],
        'mTrans': t,
      },
    ),
  },
);

MetaObject agent(String name, MetaPropertySet props) => MetaObject(
  'Scene::AgentInfo',
  fields: {'mAgentName': name, 'mAgentSceneProps': props},
);

MetaObject scene(List<MetaObject> agents) => MetaObject(
  'Scene',
  fields: {'mName': 'a.scene'},
  extra: {'agents': agents},
);

MetaObject chore({
  required List<(String, List<int>)> agents,
  required List<(String, Map<String, String>?)> resources,
}) => MetaObject(
  'Chore',
  extra: {
    'resources': [
      for (final (file, remap) in resources)
        MetaObject(
          'ChoreResource',
          fields: {
            'mhObject': MetaHandleBase(crc64OfName(file), 1),
            'mbEmbedded': false,
            'mResourceProperties': ps(
              [],
              {},
              raw: [
                if (remap != null)
                  (
                    remapKey,
                    'Map<String,String,less<String>>',
                    MetaMap([for (final e in remap.entries) (e.key, e.value)]),
                  ),
              ],
            ),
          },
        ),
    ],
    'agents': [
      for (final (name, res) in agents)
        MetaObject(
          'ChoreAgent',
          fields: {'mAgentName': name, 'mResources': res},
        ),
    ],
  },
);

MetaObject dlog(List<String> chores) => MetaObject(
  'Dlg',
  fields: {
    'x': [for (final c in chores) h(c)],
  },
);

MetaObject landb(List<int> ids) => MetaObject(
  'LanguageDB',
  fields: {
    'mLanguageResources': MetaMap([
      for (final id in ids)
        (id, MetaObject('LanguageRes', fields: {'mID': id})),
    ]),
  },
);

class MemSource implements SliceInput {
  MemSource(this.files, {List<String> extraNames = const []})
    : _names = {
        for (final n in [...files.keys, ...extraNames]) crc64OfName(n): n,
      };
  final Map<String, Object?> files;
  final Map<int, String> _names;
  @override
  Object? root(String name) => files[name];
  @override
  String? nameOf(int crc) => _names[crc];
}

MetaPropertySet character(String skl, List<String> meshes) => ps([], {
  'Skeleton File': ('Handle<Skeleton>', h(skl)),
  'D3D Mesh List': ('DCArray<Handle<D3DMesh>>', [for (final m in meshes) h(m)]),
});

/// A scene with a scene agent pointing at a.dlog, Jesse and Olivia, plus [more] agents.
Map<String, Object?> world({
  List<MetaObject> more = const [],
  Map<String, Object?> files = const {},
}) => {
  'a.scene': scene([
    agent('a.scene', ps([], {'Scene - Dialog': ('Handle<Dlg>', h('a.dlog'))})),
    agent('Jesse', ps(['skM1_jesse.prop'], {})),
    agent('Olivia', ps(['skM1_olivia.prop'], {})),
    ...more,
  ]),
  'skM1_jesse.prop': character('skM1_jesse.skl', ['j.d3dmesh']),
  'skM1_olivia.prop': character('skM1_olivia.skl', ['o.d3dmesh']),
  ...files,
};

const skls = ['skM1_jesse.skl', 'skM1_olivia.skl', 'j.d3dmesh', 'o.d3dmesh'];

/// A ChoreResource on name CRC [crc] of class [type]; optionally embedded or remapping.
MetaObject resource(
  int crc,
  String type, {
  MetaObject? embedded,
  Map<String, String>? remap,
}) => MetaObject(
  'ChoreResource',
  fields: {
    'mhObject': MetaHandleBase(crc, crc64OfName(type)),
    'mbEmbedded': embedded != null,
    'mResourceProperties': ps(
      [],
      {},
      raw: [
        if (remap != null)
          (
            remapKey,
            'Map<String,String,less<String>>',
            MetaMap([for (final e in remap.entries) (e.key, e.value)]),
          ),
      ],
    ),
  },
  extra: {'embedded': ?embedded, if (embedded != null) 'embeddedType': 'Chore'},
);

MetaObject rawChore(
  List<MetaObject> resources,
  List<(String, List<int>)> agents,
) => MetaObject(
  'Chore',
  extra: {
    'resources': resources,
    'agents': [
      for (final (n, r) in agents)
        MetaObject('ChoreAgent', fields: {'mAgentName': n, 'mResources': r}),
    ],
  },
);
