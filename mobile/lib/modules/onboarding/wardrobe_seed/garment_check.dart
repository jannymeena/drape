import 'package:camera/camera.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// On-device "is this clothing?" check for the live scan, so a still camera
/// pointed at a wall or floor doesn't spend an AI call. It never names the
/// garment — `/wardrobe/scan-item` still does that — and it only gates the
/// automatic shot: the shutter button skips it, so a garment the small model
/// misses can still be scanned.
///
/// The classifier is MediaPipe's Image Classifier with EfficientNet-Lite0
/// (ImageNet's 1000 classes) in `assets/models/garment_classifier.tflite`,
/// run natively by `GarmentClassifierChannel` (Swift / Kotlin) — the same
/// MediaPipe SDK the shape finder's pose model uses. Frames never leave the
/// phone.

/// ImageNet labels that are clothing, shoes or bags — exactly as the model
/// spells them. Case matters: "Cardigan" is the corgi, "cardigan" the knit.
const garmentLabels = <String>{
  // Tops, knits, layers.
  'jersey', 'sweatshirt', 'cardigan', 'suit', 'trench coat', 'fur coat',
  'lab coat', 'poncho', 'cloak', 'stole', 'kimono', 'abaya', 'vestment',
  'military uniform', 'bulletproof vest', 'apron', 'pajama',
  // Bottoms, dresses, swim.
  'jean', 'miniskirt', 'overskirt', 'hoopskirt', 'gown', 'sarong',
  'bikini', 'maillot', 'swimming trunks', 'brassiere',
  // Shoes.
  'running shoe', 'Loafer', 'sandal', 'cowboy boot', 'clog', 'shoe shop',
  'sock',
  // Accessories.
  'purse', 'backpack', 'wallet', 'mailbag', 'bow tie', 'Windsor tie',
  'bolo tie', 'mitten', 'bonnet', 'cowboy hat', 'feather boa',
  'handkerchief', 'necklace',
  // What a close-up of fabric, or clothes on a rail, tends to read as.
  'wool', 'velvet', 'wardrobe',
};

/// Combined score of the garment labels at or above which a frame counts
/// as clothing. Measured on the simulator (2026-11-24) through the real
/// model: a beige wall, a grey studio backdrop and a linen sheet scored
/// 0.00–0.01; single garments and outfits 0.18–0.56; busy multi-item
/// flat-lays 0.10–0.14. 0.08 keeps a wide margin on both sides. Tune on
/// devices.
const garmentThreshold = 0.08;

/// The classifier's answer: its top labels, best first, with scores.
class GarmentLabels {
  const GarmentLabels(this.labels, this.scores);

  final List<String> labels;
  final List<double> scores;

  /// Sum of the scores of every garment label in the answer.
  double get garmentScore {
    var sum = 0.0;
    for (var i = 0; i < labels.length && i < scores.length; i++) {
      if (garmentLabels.contains(labels[i])) sum += scores[i];
    }
    return sum;
  }

  bool get looksLikeClothing => garmentScore >= garmentThreshold;
}

/// Classifies an upright RGBA image on the device.
abstract interface class GarmentClassifier {
  /// Throws (e.g. [PlatformException]) when the classifier can't run; the
  /// caller treats that as "don't know" and lets the shot through.
  Future<GarmentLabels> classify(Uint8List rgba, int width, int height);
}

class MediaPipeGarmentClassifier implements GarmentClassifier {
  const MediaPipeGarmentClassifier();

  static const _channel = MethodChannel('style.zoura.mobile/garment');

  @override
  Future<GarmentLabels> classify(Uint8List rgba, int width, int height) async {
    final reply = await _channel.invokeMapMethod<String, Object?>('classify', {
      'rgba': rgba,
      'width': width,
      'height': height,
    });
    return GarmentLabels(
      [for (final l in (reply?['labels'] as List?) ?? const []) l as String],
      [
        for (final s in (reply?['scores'] as List?) ?? const [])
          (s as num).toDouble(),
      ],
    );
  }
}

final garmentClassifierProvider = Provider<GarmentClassifier>(
  (ref) => const MediaPipeGarmentClassifier(),
);

// ─── Frame → RGBA ────────────────────────────────────────────────────

/// One camera frame's pixel data, detached from [CameraImage] so it can be
/// built in tests. [bgra] frames (iOS) have one plane; YUV 4:2:0 frames
/// (Android) have Y, U and V planes.
class FramePlanes {
  const FramePlanes({
    required this.width,
    required this.height,
    required this.bgra,
    required this.planes,
    required this.rowStrides,
    required this.pixelStrides,
  });

  factory FramePlanes.of(CameraImage img) => FramePlanes(
    width: img.width,
    height: img.height,
    bgra: img.format.group == ImageFormatGroup.bgra8888,
    planes: [for (final p in img.planes) p.bytes],
    rowStrides: [for (final p in img.planes) p.bytesPerRow],
    pixelStrides: [for (final p in img.planes) p.bytesPerPixel ?? 1],
  );

  final int width;
  final int height;
  final bool bgra;
  final List<Uint8List> planes;
  final List<int> rowStrides;
  final List<int> pixelStrides;
}

/// The centre square of [frame] (the part inside the viewfinder brackets),
/// turned upright by [rotation] (the sensor orientation: 0, 90, 180 or 270°
/// clockwise) and sampled down to [side]² RGBA. Null for a format it can't
/// read. Runs synchronously: camera buffers are reused once the stream
/// callback returns.
Uint8List? frameToRgba(FramePlanes frame, {int rotation = 0, int side = 224}) {
  if (frame.bgra ? frame.planes.isEmpty : frame.planes.length < 3) return null;
  final crop = frame.width < frame.height ? frame.width : frame.height;
  final x0 = (frame.width - crop) / 2;
  final y0 = (frame.height - crop) / 2;
  final out = Uint8List(side * side * 4);
  var o = 0;
  for (var oy = 0; oy < side; oy++) {
    final v = (oy + 0.5) / side;
    for (var ox = 0; ox < side; ox++) {
      final u = (ox + 0.5) / side;
      // Upright (u, v) → sensor (x, y), both 0–1 within the square.
      final (double x, double y) = switch (rotation) {
        90 => (v, 1 - u),
        180 => (1 - u, 1 - v),
        270 => (1 - v, u),
        _ => (u, v),
      };
      final sx = (x0 + x * crop).floor().clamp(0, frame.width - 1);
      final sy = (y0 + y * crop).floor().clamp(0, frame.height - 1);
      int r, g, b;
      if (frame.bgra) {
        final i = sy * frame.rowStrides[0] + sx * 4;
        final p = frame.planes[0];
        if (i + 2 >= p.length) return null;
        b = p[i];
        g = p[i + 1];
        r = p[i + 2];
      } else {
        final yi = sy * frame.rowStrides[0] + sx;
        final ui =
            (sy >> 1) * frame.rowStrides[1] + (sx >> 1) * frame.pixelStrides[1];
        final vi =
            (sy >> 1) * frame.rowStrides[2] + (sx >> 1) * frame.pixelStrides[2];
        if (yi >= frame.planes[0].length ||
            ui >= frame.planes[1].length ||
            vi >= frame.planes[2].length) {
          return null;
        }
        final yy = frame.planes[0][yi];
        final cb = frame.planes[1][ui] - 128;
        final cr = frame.planes[2][vi] - 128;
        r = (yy + 1.402 * cr).round().clamp(0, 255);
        g = (yy - 0.344 * cb - 0.714 * cr).round().clamp(0, 255);
        b = (yy + 1.772 * cb).round().clamp(0, 255);
      }
      out[o++] = r;
      out[o++] = g;
      out[o++] = b;
      out[o++] = 255;
    }
  }
  return out;
}
