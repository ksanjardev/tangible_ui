import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:tangible_ui/tangible_ui.dart';

import 'sensors_tilt.dart';
import 'ui.dart';

/// Generated art (no network, no assets): a sky-to-dusk gradient card.
Widget _art(int i, {Widget? child}) {
  const palettes = <List<Color>>[
    <Color>[Color(0xFFFF9A5B), Color(0xFF5B3CC4)],
    <Color>[Color(0xFF36D1DC), Color(0xFF5B86E5)],
    <Color>[Color(0xFFF7971E), Color(0xFFEA4C89)],
    <Color>[Color(0xFF56AB2F), Color(0xFF0B486B)],
    <Color>[Color(0xFFDA22FF), Color(0xFF3A1C71)],
    <Color>[Color(0xFFFF512F), Color(0xFFDD2476)],
    <Color>[Color(0xFF00C6FF), Color(0xFF0072FF)],
  ];
  final c = palettes[i % palettes.length];
  return DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: c,
      ),
    ),
    child: Center(
      child: child ??
          Text('${i + 1}',
              style: const TextStyle(fontSize: 64, fontWeight: FontWeight.w800)),
    ),
  );
}

class _Page extends StatelessWidget {
  const _Page({required this.child, this.overlay});
  final Widget child;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF0E0E13),
      child: Stack(
        children: <Widget>[
          Positioned.fill(child: child),
          const Positioned(left: 0, top: 0, child: BackChip()),
          if (overlay != null) overlay!,
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Off The Wall

class OffTheWallPage extends StatefulWidget {
  const OffTheWallPage({super.key});
  @override
  State<OffTheWallPage> createState() => _OffTheWallPageState();
}

class _OffTheWallPageState extends State<OffTheWallPage> {
  final OffTheWallController _c = OffTheWallController();
  bool _hang = true; // tearable
  bool _pop = false;
  bool _restore = true;
  bool _shatter = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _Page(
      child: OffTheWall(
        controller: _c,
        tearable: _hang,
        popOnDismiss: _pop,
        restore: _restore,
        shatterOnDismiss: _shatter,
        child: const ProfileScreen(),
      ),
      overlay: Positioned(
        right: 16,
        bottom: 32,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PillButton(
              _hang ? 'Mode: hanging (tears off)' : 'Mode: elastic (top stuck)',
              onTap: () => setState(() => _hang = !_hang),
            ),
            if (_hang) ...<Widget>[
              const SizedBox(height: 10),
              PillButton(
                _restore ? 'After release: snaps back' : 'After release: stays limp',
                onTap: () => setState(() => _restore = !_restore),
              ),
              const SizedBox(height: 10),
              PillButton(
                _shatter ? 'Torn piece: shatters' : 'Torn piece: falls whole',
                onTap: () => setState(() => _shatter = !_shatter),
              ),
              const SizedBox(height: 10),
              PillButton(
                _pop ? 'Falls off = leave page' : 'Falls off = just playing',
                onTap: () => setState(() => _pop = !_pop),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  PillButton('Pull', onTap: _c.drop),
                  const SizedBox(width: 10),
                  PillButton('Restore', onTap: _c.restore),
                  const SizedBox(width: 10),
                  PillButton('Reset', onTap: _c.reset),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Cloth list

class ClothListPage extends StatefulWidget {
  const ClothListPage({super.key});
  @override
  State<ClothListPage> createState() => _ClothListPageState();
}

class _ClothListPageState extends State<ClothListPage> {
  bool _grid = false;
  bool _hang = false;

  static const List<String> _titles = <String>[
    'Morning run', 'Design review', 'Buy coffee', 'Call Dad',
    'Ship v0.2', 'Read paper', 'Gym', 'Plan trip',
  ];

  Widget _tile(int i, {required ClothEdge pin, required Axis? axis, double? height}) {
    return OffTheWall(
      pin: pin,
      dragAxis: axis,
      tearable: _hang,
      grabRadius: 0.5,
      columns: 14,
      child: Container(
        height: height,
        padding: const EdgeInsets.all(18),
        decoration: ShapeDecoration(
          gradient: LinearGradient(colors: <Color>[
            HSVColor.fromAHSV(1, (i * 47.0) % 360, 0.55, 0.95).toColor(),
            HSVColor.fromAHSV(1, (i * 47.0 + 40) % 360, 0.7, 0.75).toColor(),
          ]),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(18)),
          ),
        ),
        alignment: Alignment.centerLeft,
        child: Text(_titles[i % _titles.length],
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_grid) {
      body = Column(
        children: <Widget>[
          for (var r = 0; r < 3; r++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  children: <Widget>[
                    for (var c = 0; c < 2; c++) ...<Widget>[
                      if (c > 0) const SizedBox(width: 12),
                      Expanded(
                        child: _tile(r * 2 + c,
                            pin: ClothEdge.top, axis: null, height: double.infinity),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      );
    } else {
      body = ListView(
        padding: EdgeInsets.zero,
        children: <Widget>[
          for (var i = 0; i < _titles.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _tile(i, pin: ClothEdge.left, axis: Axis.horizontal, height: 84),
            ),
        ],
      );
    }
    return _Page(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 76, 16, 150),
        child: body,
      ),
      overlay: Positioned(
        left: 16,
        right: 16,
        bottom: 32,
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.end,
          children: <Widget>[
            PillButton(_grid ? 'Layout: grid (pull down)' : 'Layout: rows (pull sideways)',
                onTap: () => setState(() => _grid = !_grid)),
            PillButton(_hang ? 'Mode: hanging' : 'Mode: elastic',
                onTap: () => setState(() => _hang = !_hang)),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------------- Diorama

class _RidgeBorder extends ShapeBorder {
  const _RidgeBorder();
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final p = Path()..moveTo(rect.left, rect.bottom);
    p.lineTo(rect.left, rect.top + rect.height * 0.55);
    p.lineTo(rect.left + rect.width * 0.22, rect.top + rect.height * 0.25);
    p.lineTo(rect.left + rect.width * 0.38, rect.top + rect.height * 0.5);
    p.lineTo(rect.left + rect.width * 0.62, rect.top);
    p.lineTo(rect.left + rect.width * 0.85, rect.top + rect.height * 0.45);
    p.lineTo(rect.right, rect.top + rect.height * 0.3);
    p.lineTo(rect.right, rect.bottom);
    return p..close();
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
  @override
  ShapeBorder scale(double t) => this;
}

class _SkylineBorder extends ShapeBorder {
  const _SkylineBorder(this.seed, {this.minH = 0.35, this.maxH = 0.9});
  final int seed;
  final double minH, maxH;
  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;
  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);
  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final rnd = math.Random(seed);
    final p = Path()..moveTo(rect.left, rect.bottom);
    var x = rect.left;
    while (x < rect.right) {
      final w = 34 + rnd.nextDouble() * 38;
      final h = rect.height * (minH + rnd.nextDouble() * (maxH - minH));
      final x2 = math.min(rect.right, x + w);
      p.lineTo(x, rect.bottom - h);
      p.lineTo(x2, rect.bottom - h);
      x = x2;
    }
    p.lineTo(rect.right, rect.bottom);
    return p..close();
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
  @override
  ShapeBorder scale(double t) => this;
  @override
  bool operator ==(Object other) =>
      other is _SkylineBorder && other.seed == seed && other.minH == minH && other.maxH == maxH;
  @override
  int get hashCode => Object.hash(seed, minH, maxH);
}

class DioramaPage extends StatefulWidget {
  const DioramaPage({super.key});
  @override
  State<DioramaPage> createState() => _DioramaPageState();
}

class _DioramaPageState extends State<DioramaPage> {
  final SensorsTilt _tilt = SensorsTilt();
  final DioramaController _c = DioramaController();
  int _scene = 0;

  static const List<String> _names = <String>['Peaks', 'City', 'Player'];

  Widget _peaks() {
    return Stack(
      children: <Widget>[
        Positioned.fill(child: _art(1, child: const SizedBox.shrink())),
        Positioned(
          left: 40, right: 40, top: 140, height: 90,
          child: Lifted(
            depth: 14,
            shape: const StadiumBorder(),
            edge: const Color(0xFFBFD9FF),
            child: const DecoratedBox(
              decoration: ShapeDecoration(color: Color(0xFFFFFFFF), shape: StadiumBorder()),
            ),
          ),
        ),
        Positioned(
          left: 0, right: 0, bottom: 0, height: 340,
          child: Lifted(
            depth: 26,
            shape: const _RidgeBorder(),
            edge: const Color(0xFF123B66),
            child: const DecoratedBox(
              decoration: ShapeDecoration(
                shape: _RidgeBorder(),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[Color(0xFF2E7BD6), Color(0xFF0B2A52)],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 28, top: 300,
          child: _card('Tilt me', const Color(0xFFEA4C89), const Color(0xFF7A1F4B), 40),
        ),
      ],
    );
  }

  Widget _card(String text, Color color, Color edge, double depth) {
    const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20)));
    return Lifted(
      depth: depth,
      shape: shape,
      edge: edge,
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: ShapeDecoration(color: color, shape: shape),
        child: Text(text, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
      ),
    );
  }

  Widget _city() {
    Widget layer(int seed, double h, double minH, double maxH, double depth, Color top, Color bottom, Color edge) {
      final shape = _SkylineBorder(seed, minH: minH, maxH: maxH);
      return Positioned(
        left: 0, right: 0, bottom: 0, height: h,
        child: Lifted(
          depth: depth,
          shape: shape,
          edge: edge,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: shape,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[top, bottom],
              ),
            ),
          ),
        ),
      );
    }

    return Stack(
      children: <Widget>[
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xFF0B1030), Color(0xFF3A1C71), Color(0xFFD76D77)],
              ),
            ),
          ),
        ),
        Positioned(
          right: 44, top: 130, width: 84, height: 84,
          child: Lifted(
            depth: 10,
            shape: const CircleBorder(),
            edge: const Color(0xFFFFE9B0),
            child: const DecoratedBox(
              decoration: ShapeDecoration(color: Color(0xFFFFF4D6), shape: CircleBorder()),
            ),
          ),
        ),
        layer(11, 520, 0.45, 0.95, 16, const Color(0xFF5B4B8A), const Color(0xFF2B2358), const Color(0xFF241D4A)),
        layer(23, 420, 0.4, 0.9, 32, const Color(0xFF2F2A63), const Color(0xFF16133A), const Color(0xFF0E0C28)),
        layer(37, 300, 0.35, 0.85, 50, const Color(0xFF14122E), const Color(0xFF07061A), const Color(0xFF040310)),
        const Positioned(
          left: 24, top: 250,
          child: Text('NIGHT\nCITY',
              style: TextStyle(fontSize: 44, height: 0.95, fontWeight: FontWeight.w900)),
        ),
      ],
    );
  }

  Widget _player() {
    return Stack(
      children: <Widget>[
        Positioned.fill(child: _art(4, child: const SizedBox.shrink())),
        Positioned(
          left: 0, right: 0, top: 120,
          child: Center(
            child: SizedBox(
              width: 250, height: 250,
              child: Lifted(
                depth: 36,
                shape: const CircleBorder(),
                edge: const Color(0xFF2A114F),
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(child: DecoratedBox(
                      decoration: const ShapeDecoration(
                        shape: CircleBorder(),
                        gradient: SweepGradient(colors: <Color>[
                          Color(0xFFFF512F), Color(0xFFDD2476), Color(0xFF5B3CC4),
                          Color(0xFF36D1DC), Color(0xFFFF512F),
                        ]),
                      ),
                    )),
                    Center(
                      child: Container(
                        width: 54, height: 54,
                        decoration: const ShapeDecoration(color: Color(0xFF14141A), shape: CircleBorder()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: 28, right: 28, top: 410,
          child: Lifted(
            depth: 20,
            shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(22))),
            edge: const Color(0xFF1B0B38),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: const ShapeDecoration(
                color: Color(0xFF1E1233),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(22))),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Paper Moon', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                  SizedBox(height: 4),
                  Text('Tangible Sessions', style: TextStyle(fontSize: 15, color: Color(0xFFB9A8E0))),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 44, top: 340,
          child: SizedBox(
            width: 72, height: 72,
            child: Lifted(
              depth: 64,
              shape: const CircleBorder(),
              edge: const Color(0xFFB0B0B0),
              child: Container(
                decoration: const ShapeDecoration(color: Color(0xFFFFFFFF), shape: CircleBorder()),
                alignment: Alignment.center,
                child: const Text('▶', style: TextStyle(fontSize: 28, color: Color(0xFF14141A))),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scene = switch (_scene) { 0 => _peaks(), 1 => _city(), _ => _player() };
    return _Page(
      child: DioramaHost(
        tilt: _tilt,
        controller: _c,
        child: KeyedSubtree(key: ValueKey<int>(_scene), child: scene),
      ),
      overlay: Positioned(
        left: 16, right: 16, bottom: 32,
        child: Wrap(
          spacing: 8, runSpacing: 8, alignment: WrapAlignment.end,
          children: <Widget>[
            for (var i = 0; i < _names.length; i++)
              PillButton(
                i == _scene ? '● ${_names[i]}' : _names[i],
                onTap: () => setState(() => _scene = i),
              ),
            PillButton('Lift / flatten', onTap: _c.toggle),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Cover Flow

class CoverFlowPage extends StatelessWidget {
  const CoverFlowPage({super.key});
  @override
  Widget build(BuildContext context) {
    return _Page(
      child: CoverFlow(
        itemCount: 14,
        cardWidth: 240,
        cardHeight: 240,
        itemBuilder: (BuildContext context, int i) => _art(i),
      ),
    );
  }
}

// -------------------------------------------------------------------- Fan Cards

class FanCardsPage extends StatelessWidget {
  const FanCardsPage({super.key});
  @override
  Widget build(BuildContext context) {
    return _Page(
      child: FanCards(
        itemCount: 7,
        itemBuilder: (BuildContext context, int i) => _art(i),
      ),
    );
  }
}

// ---------------------------------------------------------------------- Shatter

class ShatterPage extends StatefulWidget {
  const ShatterPage({super.key});
  @override
  State<ShatterPage> createState() => _ShatterPageState();
}

class _ShatterPageState extends State<ShatterPage> {
  final GlassShatterController _c = GlassShatterController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _Page(
      child: GlassShatter(
        controller: _c,
        tapToShatter: true,
        child: const ProfileScreen(),
      ),
    );
  }
}

// ------------------------------------------------------------------------ Rift

class RiftPage extends StatefulWidget {
  const RiftPage({super.key});
  @override
  State<RiftPage> createState() => _RiftPageState();
}

class _RiftPageState extends State<RiftPage> {
  bool _dark = false;
  bool _vibrate = true;
  RiftStyle _style = RiftStyle.rift;
  int _color = 0;

  static const List<(String, Color?)> _colors = <(String, Color?)>[
    ('Red', Color(0xFFFF1744)),
    ('Cyan', Color(0xFF00E5FF)),
    ('Violet', Color(0xFFB388FF)),
    ('Gold', Color(0xFFFFC400)),
    ('No colour', null),
  ];

  static String _styleName(RiftStyle s) => switch (s) {
    RiftStyle.rift => 'Rift',
    RiftStyle.portal => 'Portal',
    RiftStyle.ring => 'Ring',
    RiftStyle.wipe => 'Wipe',
  };

  Widget _screen(bool dark) {
    final bg = dark ? const Color(0xFF0B0B10) : const Color(0xFFF4F1EA);
    final fg = dark ? const Color(0xFFFFFFFF) : const Color(0xFF14141A);
    return Container(
      color: bg,
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(dark ? 'Dark' : 'Light',
              style: TextStyle(fontSize: 56, fontWeight: FontWeight.w800, color: fg)),
          const SizedBox(height: 8),
          Text('Tap anywhere',
              style: TextStyle(fontSize: 18, color: fg.withValues(alpha: 0.6))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Page(
      child: RiftToggle(
        isDark: _dark,
        vibrate: _vibrate,
        style: _style,
        riftColor: _colors[_color].$2,
        onToggle: () => setState(() => _dark = !_dark),
        lightBuilder: (BuildContext _) => _screen(false),
        darkBuilder: (BuildContext _) => _screen(true),
      ),
      overlay: Positioned(
        right: 16,
        bottom: 32,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            PillButton(
              'Style: ${_styleName(_style)}',
              onTap: () => setState(() => _style = RiftStyle
                  .values[(_style.index + 1) % RiftStyle.values.length]),
            ),
            const SizedBox(height: 8),
            PillButton(
              'Colour: ${_colors[_color].$1}',
              onTap: () => setState(() => _color = (_color + 1) % _colors.length),
            ),
            const SizedBox(height: 8),
            PillButton(
              _vibrate ? 'Motion: vibrating' : 'Motion: smooth',
              onTap: () => setState(() => _vibrate = !_vibrate),
            ),
          ],
        ),
      ),
    );
  }
}