import 'package:flutter_test/flutter_test.dart';
import 'package:tangible_ui/tangible_ui.dart';

void main() {
  test('cloth stays finite while swinging and under a hard pull', () {
    final cloth = ClothSheet(width: 390, height: 800);
    for (var i = 0; i < 120; i++) {
      cloth.step(1 / 60);
    }
    cloth.grab(195, 400);
    for (var i = 0; i < 90; i++) {
      cloth.dragTo(195 + i * 12.0, 400 + i * 20.0);
      cloth.step(1 / 60);
    }
    cloth.release();
    for (var i = 0; i < 180; i++) {
      cloth.step(1 / 90);
    }
    cloth.project();
    for (final v in cloth.vertices) {
      expect(v.isFinite, isTrue);
    }
  });

  test('uneven frame times do not blow the sheet up', () {
    final cloth = ClothSheet(width: 390, height: 800);
    for (var i = 0; i < 300; i++) {
      cloth.step(i.isEven ? 1 / 144 : 1 / 30);
    }
    cloth.project();
    for (final v in cloth.vertices) {
      expect(v.isFinite, isTrue);
      expect(v.abs() < 5000, isTrue);
    }
  });

  test('elastic sheet stays pinned and returns home', () {
    final cloth = ClothSheet(width: 390, height: 800, elastic: true);
    cloth.grab(195, 400);
    for (var i = 0; i < 60; i++) {
      cloth.dragTo(195, 400 + i * 10.0);
      cloth.step(1 / 60);
    }
    expect(cloth.isHeld, isTrue);
    cloth.release();
    expect(cloth.anyPinned, isTrue);
    var settled = false;
    for (var i = 0; i < 60 * 12 && !settled; i++) {
      cloth.step(1 / 60, tearAt: 1.0);
      settled = cloth.atRest;
    }
    expect(cloth.anyPinned, isTrue);
    expect(settled, isTrue);
  });

  test('hanging cloth can lose all nails and leave the screen', () {
    final cloth = ClothSheet(width: 390, height: 800);
    cloth.unpin();
    for (var i = 0; i < 60 * 6 && !cloth.gone; i++) {
      cloth.step(1 / 60);
    }
    expect(cloth.anyPinned, isFalse);
    expect(cloth.gone, isTrue);
  });

  test('pulling a row far enough rips it off and releases the finger', () {
    final cloth = ClothSheet(
      width: 358,
      height: 76,
      columns: 14,
      pin: ClothEdge.left,
    );
    cloth.grab(200, 38);
    for (var i = 0; i < 80; i++) {
      cloth.dragTo(200 + i * 6.0, 38);
      cloth.step(1 / 60, tearPull: 0.3);
    }
    expect(cloth.anyPinned, isFalse);
    expect(cloth.isHeld, isFalse);
    for (var i = 0; i < 60 * 8 && !cloth.gone; i++) {
      cloth.step(1 / 60, tearPull: 0.3);
    }
    expect(cloth.gone, isTrue);
  });

  test('a rip that has started finishes without the finger', () {
    final cloth = ClothSheet(
      width: 358,
      height: 76,
      columns: 14,
      pin: ClothEdge.left,
    );
    cloth.grab(200, 38);
    for (var i = 0; i < 40; i++) {
      cloth.dragTo(200 + i * 5.0, 38);
      cloth.step(1 / 60, tearPull: 0.3);
    }
    cloth.release();
    for (var i = 0; i < 60; i++) {
      cloth.step(1 / 60, tearPull: 0.3);
    }
    expect(cloth.anyPinned, isFalse);
  });
}