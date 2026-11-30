import 'package:flutter/widgets.dart';
import 'package:tangible_ui/tangible_ui.dart';

import 'sensors_tilt.dart';
import 'ui.dart';

/// Real, working mini-apps: where each effect earns its place in a product.

void _open(BuildContext context, Widget page) {
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      pageBuilder: (BuildContext c, Animation<double> a, Animation<double> b) => page,
      transitionsBuilder: (BuildContext c, Animation<double> a, Animation<double> b,
          Widget child) =>
          FadeTransition(opacity: a, child: child),
    ),
  );
}

class _Shell extends StatelessWidget {
  const _Shell({required this.child, this.overlay}) : color = const Color(0xFF0E0E13);
  final Widget child;
  final Widget? overlay;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: color,
      child: Stack(
        children: <Widget>[
          Positioned.fill(child: child),
          const Positioned(left: 0, top: 0, child: BackChip()),
          ?overlay,
        ],
      ),
    );
  }
}

class UseCasesPage extends StatelessWidget {
  const UseCasesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final items = <(String, String, String, Widget)>[
      ('Inbox: tear to delete', 'Mail, chat, notifications, to-dos. A delete gesture people remember.',
      'OffTheWall on each row', const InboxDemo()),
      ('Welcome sheet: yank to skip', 'Onboarding, promos, tutorials. Pull it down and leave.',
      'OffTheWall + Diorama, popOnDismiss', const WelcomeDemo()),
      ('Wallet: pick a card', 'Payment methods, tickets, loyalty cards, profiles.',
      'FanCards', const WalletDemo()),
      ('Albums: browse and play', 'Music, movies, products, templates, photo albums.',
      'CoverFlow', const AlbumsDemo()),
      ('Settings: dark mode', 'A theme switch that feels like an event.',
      'RiftToggle + controller', const ThemeDemo()),
      ('Discard draft: shatter', 'Destructive confirmations, "report sent", cleared carts.',
      'GlassShatter', const DiscardDemo()),
    ];
    return _Shell(
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 72, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text('Real-world uses',
                  style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              const Text('Each one is a small working screen, not a tech demo.',
                  style: TextStyle(fontSize: 15, color: Color(0xFFB0B0C0))),
              const SizedBox(height: 24),
              for (final it in items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _open(context, it.$4),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(18),
                      decoration: const ShapeDecoration(
                        color: Color(0xFF22222C),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.all(Radius.circular(20))),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(it.$1,
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 4),
                          Text(it.$2,
                              style: const TextStyle(fontSize: 14, color: Color(0xFFB0B0C0))),
                          const SizedBox(height: 8),
                          Text(it.$3,
                              style: const TextStyle(fontSize: 12, color: Color(0xFF8E8AFF))),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------- Inbox

class _Mail {
  const _Mail(this.id, this.from, this.subject, this.time);
  final int id;
  final String from, subject, time;
}

class InboxDemo extends StatefulWidget {
  const InboxDemo({super.key});
  @override
  State<InboxDemo> createState() => _InboxDemoState();
}

class _InboxDemoState extends State<InboxDemo> {
  static const List<_Mail> _all = <_Mail>[
    _Mail(0, 'Maya', 'Lunch tomorrow?', '09:12'),
    _Mail(1, 'GitHub', 'Your pull request was merged', '08:40'),
    _Mail(2, 'Calendar', 'Design review at 15:00', 'Yesterday'),
    _Mail(3, 'Alex', 'Call me when you are free', 'Yesterday'),
    _Mail(4, 'Newsletter', 'This week in Flutter', 'Mon'),
    _Mail(5, 'Store', 'Your order has shipped', 'Mon'),
    _Mail(6, 'Bank', 'Your statement is ready', 'Sun'),
  ];
  late List<_Mail> _mails = List<_Mail>.of(_all);
  bool _shatter = false;

  Widget _row(_Mail m) {
    final hue = (m.id * 53.0) % 360;
    const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16)));
    return OffTheWall(
      key: ValueKey<int>(m.id),
      pin: ClothEdge.left,
      dragAxis: Axis.horizontal,
      grabRadius: 0.6,
      columns: 14,
      removeOnDismiss: true,
      shatterOnDismiss: _shatter,
      shatterStyle: ShatterStyle.dust,
      onRemoved: () {
        if (mounted) setState(() => _mails = _mails.where((x) => x.id != m.id).toList());
      },
      // The gap below the row lives inside the cloth, so it closes with it.
      child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            height: 76,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: const ShapeDecoration(color: Color(0xFF22222C), shape: shape),
            child: Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    color: HSVColor.fromAHSV(1, hue, 0.55, 0.9).toColor(),
                    shape: const CircleBorder(),
                  ),
                  child: Text(m.from[0],
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(m.from, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      Text(m.subject,
                          style: const TextStyle(fontSize: 14, color: Color(0xFFB0B0C0))),
                    ],
                  ),
                ),
                Text(m.time, style: const TextStyle(fontSize: 12, color: Color(0xFF8A8A9A))),
              ],
            ),
          )),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Shell(
      overlay: Positioned(
        right: 16,
        bottom: 32,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            PillButton(_shatter ? 'Rip: turns to dust' : 'Rip: falls',
                onTap: () => setState(() => _shatter = !_shatter)),
            const SizedBox(width: 10),
            PillButton('Restore all',
                onTap: () => setState(() => _mails = List<_Mail>.of(_all))),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 70, 16, 100),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('Inbox', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
            const Text('Pull a message to the right and rip it off.',
                style: TextStyle(fontSize: 14, color: Color(0xFFB0B0C0))),
            const SizedBox(height: 14),
            Expanded(
              child: _mails.isEmpty
                  ? const Center(
                  child: Text('Inbox zero', style: TextStyle(fontSize: 26, color: Color(0xFF8A8A9A))))
                  : ListView(
                padding: EdgeInsets.zero,
                children: <Widget>[
                  for (final m in _mails)
                    _row(m),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------- Welcome

class WelcomeDemo extends StatefulWidget {
  const WelcomeDemo({super.key});
  @override
  State<WelcomeDemo> createState() => _WelcomeDemoState();
}

class _WelcomeDemoState extends State<WelcomeDemo> {
  final SensorsTilt _tilt = SensorsTilt();

  @override
  Widget build(BuildContext context) {
    const round = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(24)));
    final welcome = DioramaHost(
      tilt: _tilt,
      dragToTilt: false,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(0xFF5B3CC4), Color(0xFFEA4C89), Color(0xFFFF9A5B)],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0, right: 0, top: 150,
            child: Center(
              child: SizedBox(
                width: 150, height: 150,
                child: Lifted(
                  depth: 40,
                  shape: const CircleBorder(),
                  edge: const Color(0xFFBBA8FF),
                  child: Container(
                    alignment: Alignment.center,
                    decoration: const ShapeDecoration(color: Color(0xFFFFFFFF), shape: CircleBorder()),
                    child: const Text('✦', style: TextStyle(fontSize: 64, color: Color(0xFF5B3CC4))),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 28, right: 28, top: 350,
            child: Lifted(
              depth: 22,
              shape: round,
              edge: const Color(0xFF2A114F),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: const ShapeDecoration(color: Color(0xCC1E1233), shape: round),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text('Welcome aboard',
                        style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800)),
                    SizedBox(height: 8),
                    Text('Tilt your phone. Not interested in the tour? Grab the sheet and yank it off.',
                        style: TextStyle(fontSize: 16, color: Color(0xFFD8CCFF))),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0, right: 0, bottom: 56,
            child: Center(
              child: GestureDetector(
                onTap: () => Navigator.of(context).maybePop(),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
                  decoration: const ShapeDecoration(color: Color(0xFFFFFFFF), shape: StadiumBorder()),
                  child: const Text('Get started',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: Color(0xFF14141A))),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return _Shell(
      child: OffTheWall(popOnDismiss: true, grabRadius: 0.5, child: welcome),
    );
  }
}

// ---------------------------------------------------------------------- Wallet

class WalletDemo extends StatefulWidget {
  const WalletDemo({super.key});
  @override
  State<WalletDemo> createState() => _WalletDemoState();
}

class _WalletDemoState extends State<WalletDemo> {
  static const List<(String, String, String, List<Color>)> _cards = <(String, String, String, List<Color>)>[
    ('Visa', '4242', '\$1,240.50', <Color>[Color(0xFF1A2980), Color(0xFF26D0CE)]),
    ('Mastercard', '5510', '\$312.08', <Color>[Color(0xFFFF512F), Color(0xFFDD2476)]),
    ('Debit', '9860', '\$1,450.00', <Color>[Color(0xFF11998E), Color(0xFF38EF7D)]),
    ('Travel', '8600', '\$820.00', <Color>[Color(0xFF8E2DE2), Color(0xFF4A00E0)]),
    ('Savings', '0017', '\$5,000.00', <Color>[Color(0xFF232526), Color(0xFF616161)]),
  ];
  int? _sel;
  bool _paid = false;

  @override
  Widget build(BuildContext context) {
    final sel = _sel;
    return _Shell(
      overlay: Positioned(
        left: 20, right: 20, top: 74,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text('Wallet', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              _paid
                  ? 'Paid \$42.00 ✓'
                  : sel == null
                  ? 'Tap a card to pay with it'
                  : '${_cards[sel].$1} •• ${_cards[sel].$2}  ·  ${_cards[sel].$3}',
              style: const TextStyle(fontSize: 15, color: Color(0xFFB0B0C0)),
            ),
            if (sel != null && !_paid) ...<Widget>[
              const SizedBox(height: 12),
              PillButton('Pay \$42.00', onTap: () => setState(() => _paid = true)),
            ],
          ],
        ),
      ),
      child: FanCards(
        itemCount: _cards.length,
        onSelected: (int? i) => setState(() {
          _sel = i;
          _paid = false;
        }),
        itemBuilder: (BuildContext context, int i) {
          final c = _cards[i];
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: c.$4,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(c.$1, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const Spacer(),
                  Text('•••• ${c.$2}', style: const TextStyle(fontSize: 18)),
                  const SizedBox(height: 4),
                  Text(c.$3, style: const TextStyle(fontSize: 14, color: Color(0xCCFFFFFF))),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------- Albums

class AlbumsDemo extends StatefulWidget {
  const AlbumsDemo({super.key});
  @override
  State<AlbumsDemo> createState() => _AlbumsDemoState();
}

class _AlbumsDemoState extends State<AlbumsDemo> {
  static const List<(String, String)> _albums = <(String, String)>[
    ('Paper Moon', 'Tangible Sessions'), ('Night City', 'Glass Hours'),
    ('Fan Club', 'The Springs'), ('Rift', 'Red Lightning'),
    ('Diorama', 'Layered'), ('Soft Cloth', 'Wind & Nails'),
    ('Shards', 'Impact Point'), ('Cover Flow', 'Old School'),
  ];
  int _i = 0;
  bool _playing = false;

  @override
  Widget build(BuildContext context) {
    final a = _albums[_i];
    return _Shell(
      overlay: Positioned(
        left: 0, right: 0, bottom: 40,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(a.$1, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(a.$2, style: const TextStyle(fontSize: 15, color: Color(0xFFB0B0C0))),
            const SizedBox(height: 14),
            PillButton(_playing ? '❚❚ Playing' : '▶ Play',
                onTap: () => setState(() => _playing = !_playing)),
          ],
        ),
      ),
      child: CoverFlow(
        itemCount: _albums.length,
        cardWidth: 230,
        cardHeight: 230,
        onIndexChanged: (int i) => setState(() {
          _i = i;
          _playing = false;
        }),
        itemBuilder: (BuildContext context, int i) {
          final h = (i * 47.0) % 360;
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  HSVColor.fromAHSV(1, h, 0.65, 0.95).toColor(),
                  HSVColor.fromAHSV(1, (h + 50) % 360, 0.8, 0.6).toColor(),
                ],
              ),
            ),
            child: Center(
              child: Text(_albums[i].$1[0],
                  style: const TextStyle(fontSize: 90, fontWeight: FontWeight.w900, color: Color(0x66FFFFFF))),
            ),
          );
        },
      ),
    );
  }
}

// ----------------------------------------------------------------------- Theme

class ThemeDemo extends StatefulWidget {
  const ThemeDemo({super.key});
  @override
  State<ThemeDemo> createState() => _ThemeDemoState();
}

class _ThemeDemoState extends State<ThemeDemo> {
  final RiftToggleController _c = RiftToggleController();
  final GlobalKey _riftKey = GlobalKey();
  bool _dark = false;
  bool _vibrate = true;

  void _toggleFrom(Offset global) {
    final box = _riftKey.currentContext?.findRenderObject() as RenderBox?;
    _c.toggle(at: box?.globalToLocal(global));
  }

  Widget _settings(bool dark) {
    final bg = dark ? const Color(0xFF0B0B10) : const Color(0xFFF4F1EA);
    final fg = dark ? const Color(0xFFFFFFFF) : const Color(0xFF14141A);
    final card = dark ? const Color(0xFF1A1A22) : const Color(0xFFFFFFFF);
    Widget row(String t, {Widget? trailing}) => Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      decoration: ShapeDecoration(
        color: card,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: Text(t, style: TextStyle(fontSize: 17, color: fg))),
          ?trailing,
        ],
      ),
    );
    return Container(
      color: bg,
      padding: const EdgeInsets.fromLTRB(20, 84, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Settings', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: fg)),
          const SizedBox(height: 18),
          row('Notifications'),
          row('Privacy'),
          row('Language'),
          row(
            'Dark mode',
            trailing: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (TapUpDetails d) => _toggleFrom(d.globalPosition),
              child: Container(
                width: 56,
                height: 32,
                padding: const EdgeInsets.all(3),
                alignment: dark ? Alignment.centerRight : Alignment.centerLeft,
                decoration: ShapeDecoration(
                  color: dark ? const Color(0xFFFF1744) : const Color(0xFFBDBDBD),
                  shape: const StadiumBorder(),
                ),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: const ShapeDecoration(color: Color(0xFFFFFFFF), shape: CircleBorder()),
                ),
              ),
            ),
          ),
          row(
            _vibrate ? 'Switch style: vibrating' : 'Switch style: smooth',
            trailing: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _vibrate = !_vibrate),
              child: Text('Change', style: TextStyle(color: fg.withValues(alpha: 0.6))),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _Shell(
      child: RiftToggle(
        key: _riftKey,
        controller: _c,
        tapToToggle: false,
        isDark: _dark,
        vibrate: _vibrate,
        onToggle: () => setState(() => _dark = !_dark),
        lightBuilder: (BuildContext _) => _settings(false),
        darkBuilder: (BuildContext _) => _settings(true),
      ),
    );
  }
}

// --------------------------------------------------------------------- Discard

class DiscardDemo extends StatefulWidget {
  const DiscardDemo({super.key});
  @override
  State<DiscardDemo> createState() => _DiscardDemoState();
}

class _DiscardDemoState extends State<DiscardDemo> {
  final GlassShatterController _c = GlassShatterController();
  final GlobalKey _glassKey = GlobalKey();
  bool _discarded = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _discard(Offset global) {
    final box = _glassKey.currentContext?.findRenderObject() as RenderBox?;
    _c.shatter(
      at: box?.globalToLocal(global),
      onComplete: () {
        if (mounted) setState(() => _discarded = true);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(22)));
    final Widget screen = _discarded
        ? Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Text('Draft discarded',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          PillButton('Undo', onTap: () => setState(() => _discarded = false)),
        ],
      ),
    )
        : Padding(
      padding: const EdgeInsets.fromLTRB(20, 84, 20, 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text('New post', style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(20),
              width: double.infinity,
              decoration: const ShapeDecoration(color: Color(0xFF22222C), shape: shape),
              child: const Text(
                'Today I published my first Flutter package. It has cloth, glass, '
                    'parallax and a portal for switching themes...',
                style: TextStyle(fontSize: 18, height: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (TapUpDetails d) => _discard(d.globalPosition),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 16),
              alignment: Alignment.center,
              decoration: const ShapeDecoration(color: Color(0xFFE5393A), shape: StadiumBorder()),
              child: const Text('Discard draft',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
    return _Shell(
      child: GlassShatter(key: _glassKey, controller: _c, child: screen),
    );
  }
}