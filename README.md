# tangible_ui

Six smooth, physical-feeling screen effects for Flutter. Pure Flutter, no native code.

📖 [Full documentation](https://sanjarkarimov.uz/packages/tangible_ui) ·
📱 [Try the demo app (Android APK)](https://github.com/ksanjardev/tangible_ui/releases/latest) ·
💻 [Source code](https://github.com/ksanjardev/tangible_ui)

![Tear a list item into dust](https://raw.githubusercontent.com/ksanjardev/tangible_ui/main/screenshots/pub_dev_image1.jpg)

## Install

```
flutter pub add tangible_ui
```

```dart
import 'package:tangible_ui/tangible_ui.dart';
```

Works on Android and iOS.

## Effects

| Widget | What it does |
| --- | --- |
| `OffTheWall` | Your screen becomes 3D cloth nailed to the wall. Drag it; pull hard and the nails tear out. |
| `DioramaHost` + `Lifted` | Tilt-parallax paper layers that slide over their own shadows and cut edges. |
| `CoverFlow` | 3D Cover Flow with spring-snap and tap-to-focus. |
| `FanCards` | A fan of cards; tap one and it springs out. |
| `GlassShatter` | Smashes any widget into Voronoi glass shards from the tap point. |
| `RiftToggle` | Theme switch that tears open a glowing, lightning-edged rift. |

## Quick start

```dart
OffTheWall(child: MyScreen());

GlassShatter(tapToShatter: true, child: MyScreen());

RiftToggle(
  isDark: dark,
  onToggle: () => setState(() => dark = !dark),
  lightBuilder: (_) => LightScreen(),
  darkBuilder: (_) => DarkScreen(),
);

DioramaHost(
  tilt: myTiltSource, // any TiltSource; GyroIntegrator does the maths
  child: Stack(children: [
    background,
    Lifted(depth: 24, shape: myShape, child: foreground),
  ]),
);
```

### RiftToggle options

```dart
RiftToggle(
  style: RiftStyle.rift,        // rift (full), portal (calm), ring (ring only), wipe (nothing drawn)
  riftColor: Color(0xFF00E5FF), // any colour; null = no colour at all
  sparkColors: [Colors.white],  // optional; default is derived from riftColor
  origin: RiftOrigin.tap,       // or RiftOrigin.center
  curve: Curves.easeInOut,
  vibrate: true,                // haptics (every style) + shake/wobble (rift style)
  lightning: true,
  ...
);
```

### OffTheWall options

```dart
OffTheWall(
  tearable: true,            // false: elastic sheet, stretches and snaps back, never tears
  pin: ClothEdge.left,       // which edge is nailed
  grabRadius: 0.5,           // size of the finger's grip (fraction of width)
  dragAxis: Axis.horizontal, // only start on this axis (rows inside a scrolling list)
  restore: true,             // spring back to the live, tappable widget after release
  tearPull: 0.3,             // pull this far (fraction of size) and it rips
  removeOnDismiss: true,     // after it falls, close its own space...
  onRemoved: () => deleteItem(),
  shatterOnDismiss: true,    // ...and break the torn piece up on the way
  shatterStyle: ShatterStyle.dust, // or .glass
  child: MyRow(),
);
```

All widgets need bounded constraints. Platform views (maps, WebViews) cannot be captured by `OffTheWall` or `GlassShatter`.

## Why it is smooth

- Per-frame motion runs on `Flow`, `reclip` and `repaint` listenables: no widget rebuilds while animating.
- Cloth and shards live in flat typed lists; nothing is allocated per frame. Shards are one `drawVertices` call.
- Cloth Verlet is time-corrected, so uneven frame times and 90/120 Hz screens do not jerk.
- Tickers sleep when nothing moves.
- Content is captured once into a texture and cached.

**Measure in `--profile` or `--release`.** Debug mode is several times slower and says nothing about what users see.

## Tilt

The package ships no sensor dependency. Implement `TiltSource` (`eye`, `start`, `stop`) and feed a `GyroIntegrator` from any gyroscope stream; the example does this with `sensors_plus`.

## Credits

The effects are Flutter reimplementations inspired by Tetiana Synytsyna's
[tbahlai/animations](https://github.com/tbahlai/animations) collection, written from scratch for Flutter.

## License

MIT. See [LICENSE](LICENSE).
