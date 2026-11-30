import 'dart:typed_data';
import 'dart:ui' as ui;

final Float64List _identity = Float64List.fromList(<double>[
  1, 0, 0, 0, //
  0, 1, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
]);

/// A paint that samples [image] in image-pixel coordinates.
///
/// Use it with `Canvas.drawVertices` and texture coordinates expressed in
/// image pixels.
ui.Paint texturePaint(ui.Image image) => ui.Paint()
  ..shader = ui.ImageShader(
    image,
    ui.TileMode.clamp,
    ui.TileMode.clamp,
    _identity,
  )
  ..filterQuality = ui.FilterQuality.medium
  ..isAntiAlias = false;

/// Texture coordinates for a [columns] x [rows] node grid covering an image.
Float32List gridTextureCoordinates({
  required int columns,
  required int rows,
  required int imageWidth,
  required int imageHeight,
}) {
  final out = Float32List(columns * rows * 2);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < columns; c++) {
      final i = (r * columns + c) * 2;
      out[i] = c / (columns - 1) * imageWidth;
      out[i + 1] = r / (rows - 1) * imageHeight;
    }
  }
  return out;
}

/// Device pixel ratio capped so captured textures stay a sane size.
double captureRatio(double devicePixelRatio) =>
    devicePixelRatio < 1.0 ? 1.0 : (devicePixelRatio > 3.0 ? 3.0 : devicePixelRatio);
