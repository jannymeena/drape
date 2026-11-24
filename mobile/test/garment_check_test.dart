import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/modules/onboarding/wardrobe_seed/garment_check.dart';

/// A 2×2 BGRA frame: red, green / blue, white (row by row).
FramePlanes _bgra2x2() => FramePlanes(
  width: 2,
  height: 2,
  bgra: true,
  planes: [
    Uint8List.fromList([
      0, 0, 255, 255, /**/ 0, 255, 0, 255, // red, green
      255, 0, 0, 255, /**/ 255, 255, 255, 255, // blue, white
    ]),
  ],
  rowStrides: [8],
  pixelStrides: [4],
);

/// RGB of the output pixel at (x, y) in a [side]² RGBA buffer.
List<int> _px(Uint8List rgba, int side, int x, int y) {
  final i = (y * side + x) * 4;
  return [rgba[i], rgba[i + 1], rgba[i + 2]];
}

void main() {
  group('looksLikeClothing', () {
    test('garment labels add up to the verdict', () {
      expect(
        const GarmentLabels(
          ['jersey', 'wool', 'pillow'],
          [0.10, 0.08, 0.5],
        ).looksLikeClothing,
        isTrue, // 0.18 of clothing clears the threshold
      );
      expect(
        const GarmentLabels(
          ['pillow', 'quilt', 'jersey'],
          [0.6, 0.3, 0.05],
        ).looksLikeClothing,
        isFalse,
      );
    });

    test('labels are case-sensitive: "Cardigan" is the corgi', () {
      expect(
        const GarmentLabels(['Cardigan'], [0.9]).looksLikeClothing,
        isFalse,
      );
      expect(
        const GarmentLabels(['cardigan'], [0.9]).looksLikeClothing,
        isTrue,
      );
    });
  });

  group('frameToRgba', () {
    test('samples BGRA as RGB, upright as captured', () {
      final out = frameToRgba(_bgra2x2(), side: 2)!;
      expect(_px(out, 2, 0, 0), [255, 0, 0]); // red
      expect(_px(out, 2, 1, 0), [0, 255, 0]); // green
      expect(_px(out, 2, 0, 1), [0, 0, 255]); // blue
      expect(_px(out, 2, 1, 1), [255, 255, 255]); // white
      expect(out[3], 255); // opaque
    });

    test('turns a 90° sensor frame upright (clockwise)', () {
      // Rotating [red green / blue white] a quarter turn clockwise gives
      // [blue red / white green].
      final out = frameToRgba(_bgra2x2(), rotation: 90, side: 2)!;
      expect(_px(out, 2, 0, 0), [0, 0, 255]); // blue
      expect(_px(out, 2, 1, 0), [255, 0, 0]); // red
      expect(_px(out, 2, 0, 1), [255, 255, 255]); // white
      expect(_px(out, 2, 1, 1), [0, 255, 0]); // green
    });

    test('crops a wide frame to its centre square', () {
      // 4×2: only the middle two columns (green) should be sampled.
      final row = <int>[
        for (final c in [
          [0, 0, 255],
          [0, 255, 0],
          [0, 255, 0],
          [0, 0, 255],
        ]) ...[...c, 255],
      ];
      final frame = FramePlanes(
        width: 4,
        height: 2,
        bgra: true,
        planes: [
          Uint8List.fromList([...row, ...row]),
        ],
        rowStrides: [16],
        pixelStrides: [4],
      );
      final out = frameToRgba(frame, side: 4)!;
      for (var x = 0; x < 4; x++) {
        expect(_px(out, 4, x, 0), [0, 255, 0]);
      }
    });

    test('converts YUV 4:2:0 (grey stays grey)', () {
      final frame = FramePlanes(
        width: 2,
        height: 2,
        bgra: false,
        planes: [
          Uint8List.fromList([128, 128, 128, 128]), // Y
          Uint8List.fromList([128]), // U (neutral)
          Uint8List.fromList([128]), // V (neutral)
        ],
        rowStrides: [2, 1, 1],
        pixelStrides: [1, 1, 1],
      );
      expect(_px(frameToRgba(frame, side: 2)!, 2, 1, 1), [128, 128, 128]);
    });

    test('an unreadable frame gives null', () {
      final frame = FramePlanes(
        width: 2,
        height: 2,
        bgra: false,
        planes: [Uint8List(4)], // YUV with one plane
        rowStrides: [2],
        pixelStrides: [1],
      );
      expect(frameToRgba(frame), isNull);
    });
  });
}
