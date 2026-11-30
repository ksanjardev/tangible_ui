/// Smooth, physical-feeling screen effects for Flutter: cloth you pull off the
/// wall, parallax dioramas, Cover Flow, fan cards, shattering glass and a rift
/// theme switch.
///
/// Pure Flutter, no native code. Judge smoothness in `--profile` or
/// `--release`, never in debug.
library;

export 'src/cover_flow/cover_flow.dart' show CoverFlow;
export 'src/diorama/diorama.dart'
    show DioramaController, DioramaHost, DioramaScope, Lifted;
export 'src/diorama/tilt_source.dart' show GyroIntegrator, TiltSource;
export 'src/fan_cards/fan_cards.dart' show FanCards;
export 'src/glass_shatter/glass_shatter.dart'
    show GlassShatter, GlassShatterController;
export 'src/glass_shatter/shard_geometry.dart' show ShardSet;
export 'src/off_the_wall/cloth_sheet.dart' show ClothEdge, ClothSheet;
export 'src/off_the_wall/off_the_wall.dart' show OffTheWall, OffTheWallController, ShatterStyle;
export 'src/rift_toggle/rift_toggle.dart' show RiftToggle, RiftToggleController, RiftStyle, RiftOrigin;