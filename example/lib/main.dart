import 'package:flutter/widgets.dart';

import 'pages.dart';
import 'use_cases.dart';

void main() => runApp(const ExampleApp());

/// Gallery app. Uses only `widgets.dart`: no Material.
class ExampleApp extends StatelessWidget {
  const ExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: const Color(0xFF14141A),
      debugShowCheckedModeBanner: false,
      textStyle: const TextStyle(
        fontSize: 16,
        color: Color(0xFFFFFFFF),
        decoration: TextDecoration.none,
      ),
      home: const HomePage(),
      pageRouteBuilder: <T>(RouteSettings settings, WidgetBuilder builder) {
        return PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (BuildContext context, Animation<double> a, Animation<double> b) =>
              builder(context),
          transitionsBuilder: (BuildContext context, Animation<double> a,
                  Animation<double> b, Widget child) =>
              FadeTransition(opacity: a, child: child),
        );
      },
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFF14141A),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const SizedBox(height: 24),
              const Text(
                'Tangible UI',
                style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              const Text(
                'Screens that behave like material.',
                style: TextStyle(fontSize: 17, color: Color(0xFFB0B0C0)),
              ),
              const SizedBox(height: 32),
              _Tile(
                title: 'Real-world uses',
                subtitle: 'Six working mini-apps: inbox, wallet, albums, settings and more.',
                page: const UseCasesPage(),
              ),
              _Tile(
                title: 'Off The Wall',
                subtitle: 'Drag the screen off its nails. Pull hard and it tears loose.',
                page: const OffTheWallPage(),
              ),
              _Tile(
                title: 'Cloth List',
                subtitle: 'Pull single rows or grid cells; each is its own cloth.',
                page: const ClothListPage(),
              ),
              _Tile(
                title: 'Diorama',
                subtitle: 'Tilt the phone, or drag. Layers slide over their shadows.',
                page: const DioramaPage(),
              ),
              _Tile(
                title: 'Cover Flow',
                subtitle: 'Fling through 3D cards that snap on springs.',
                page: const CoverFlowPage(),
              ),
              _Tile(
                title: 'Fan Cards',
                subtitle: 'Tap a card out of the fan.',
                page: const FanCardsPage(),
              ),
              _Tile(
                title: 'Glass Shatter',
                subtitle: 'Tap anywhere to smash the screen at that point.',
                page: const ShatterPage(),
              ),
              _Tile(
                title: 'Rift Toggle',
                subtitle: 'Tap to tear open the other theme.',
                page: const RiftPage(),
              ),
              const SizedBox(height: 16),
              const Text(
                'Tip: run with --profile or --release. Debug mode is far slower than what users see.',
                style: TextStyle(fontSize: 13, color: Color(0xFF7A7A8C)),
              ),
            ],
          )),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.title, required this.subtitle, required this.page});

  final String title;
  final String subtitle;
  final Widget page;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.of(context).push(
          PageRouteBuilder<void>(
            pageBuilder: (BuildContext c, Animation<double> a, Animation<double> b) => page,
            transitionsBuilder: (BuildContext c, Animation<double> a,
                    Animation<double> b, Widget child) =>
                FadeTransition(opacity: a, child: child),
          ),
        ),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(20),
          decoration: const ShapeDecoration(
            color: Color(0xFF22222C),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(20)),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(subtitle, style: const TextStyle(fontSize: 14, color: Color(0xFFB0B0C0))),
            ],
          ),
        ),
      ),
    );
  }
}
