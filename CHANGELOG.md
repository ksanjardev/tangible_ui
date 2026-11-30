## 0.1.2

- Added documentation link.



## 0.1.1

- Fixed repository and issue tracker links.
- Added screenshots and RiftToggle documentation.


## 0.1.0

Initial release.

- **OffTheWall**: your widget as 3D cloth. Soft finger grip, hanging or elastic mode, pin edge,
  rip-to-tear with `tearPull`, snap back to the live widget (`restore`), pop the route
  (`popOnDismiss`), delete list rows with `removeOnDismiss`, and break torn pieces into glass or dust
  (`shatterOnDismiss`, `ShatterStyle`).
- **DioramaHost / Lifted**: tilt-parallax layers with baked shadows and edges.
- **CoverFlow**: 3D carousel with spring snapping and infinite wrap.
- **FanCards**: spring-driven card fan with selection.
- **GlassShatter**: Voronoi glass shards from the impact point.
- **RiftToggle**: theme switch that tears a glowing rift open from the tap. Four styles
  (`RiftStyle.rift`, `portal`, `ring`, `wipe`), any `riftColor` or none (`null`), custom
  `sparkColors`, `origin`, `curve`, smooth or vibrating motion with optional haptics, and a
  controller.
- No native dependencies. Tilt input through the `TiltSource` interface.