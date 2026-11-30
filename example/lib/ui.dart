import 'package:flutter/widgets.dart';

/// Small building blocks so the example needs no Material dependency
/// (`material.dart` is deprecated in Flutter 3.50).

class PillButton extends StatelessWidget {
  const PillButton(this.label, {super.key, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        decoration: ShapeDecoration(
          color: const Color(0xFFFFFFFF),
          shape: const StadiumBorder(),
          shadows: const <BoxShadow>[
            BoxShadow(color: Color(0x44000000), blurRadius: 12, offset: Offset(0, 4)),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFF111111),
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class BackChip extends StatelessWidget {
  const BackChip({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: const ShapeDecoration(
              color: Color(0x99000000),
              shape: StadiumBorder(),
            ),
            child: const Text(
              '‹ Back',
              style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 14),
            ),
          ),
        ),
      ),
    );
  }
}

/// A full-screen "app screen" with real, tappable controls, so the effects
/// are shown on something alive (buttons keep working after a cloth pull).
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _following = false;
  bool _shared = false;
  int _likes = 128;
  bool _liked = false;

  Widget _action(String label, VoidCallback onTap, {bool active = false}) {
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            color: active ? const Color(0xFFFFFFFF) : const Color(0x33FFFFFF),
            shape: const StadiumBorder(),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: active ? const Color(0xFF5B3CC4) : const Color(0xFFFFFFFF),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFFFF9A5B), Color(0xFFEA4C89), Color(0xFF5B3CC4)],
        ),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 72, 28, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 88,
                height: 88,
                decoration: const ShapeDecoration(
                  color: Color(0xFFFFFFFF),
                  shape: CircleBorder(),
                ),
                alignment: Alignment.center,
                child: const Text('T',
                    style: TextStyle(
                        fontSize: 40, color: Color(0xFF5B3CC4), fontWeight: FontWeight.w700)),
              ),
              const SizedBox(height: 24),
              const Text('Tangible UI',
                  style: TextStyle(
                      fontSize: 38, fontWeight: FontWeight.w800, color: Color(0xFFFFFFFF))),
              const SizedBox(height: 8),
              const Text(
                'Screens that behave like material.',
                style: TextStyle(fontSize: 18, color: Color(0xFFFFFFFF)),
              ),
              const SizedBox(height: 24),
              Row(
                children: <Widget>[
                  _action(_following ? 'Following ✓' : 'Follow',
                      () => setState(() => _following = !_following),
                      active: _following),
                  const SizedBox(width: 10),
                  _action('♥ $_likes', () {
                    setState(() {
                      _liked = !_liked;
                      _likes += _liked ? 1 : -1;
                    });
                  }, active: _liked),
                  const SizedBox(width: 10),
                  _action(_shared ? 'Copied ✓' : 'Share',
                      () => setState(() => _shared = !_shared),
                      active: _shared),
                ],
              ),
              const SizedBox(height: 24),
              for (final line in const <String>[
                'Hangs like cloth',
                'Shatters like glass',
                'Lifts like paper',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(18),
                    decoration: const ShapeDecoration(
                      color: Color(0x33FFFFFF),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.all(Radius.circular(18))),
                    ),
                    child: Text(line,
                        style: const TextStyle(fontSize: 18, color: Color(0xFFFFFFFF))),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
