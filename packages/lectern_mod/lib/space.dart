/// The space of a scene for a mod: rays, free room, floors, ways and blocks over
/// its cells. The code runs in the mod, on the cells that Lectern cut.
library;

export 'src/space/scene_space.dart';
export 'src/space/space_blocks.dart';
export 'src/space/space_body.dart';
export 'src/space/space_floors.dart' hide FloorScan;
export 'src/space/space_grid.dart';
export 'src/space/space_light.dart';
export 'src/space/space_ways.dart';
