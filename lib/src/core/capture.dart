import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Rasterises the [RepaintBoundary] attached to [key] into an image.
///
/// Returns null if the boundary is not mounted. The caller owns the returned
/// image and must call `dispose()` on it.
///
/// Limitation: platform views (maps, WebViews) cannot be captured.
Future<ui.Image?> captureBoundary(
  GlobalKey key, {
  double pixelRatio = 2.0,
}) async {
  final object = key.currentContext?.findRenderObject();
  if (object is! RenderRepaintBoundary) return null;
  if (kDebugMode && object.debugNeedsPaint) {
    await SchedulerBinding.instance.endOfFrame;
  }
  try {
    return await object.toImage(pixelRatio: pixelRatio);
  } catch (_) {
    return null;
  }
}
