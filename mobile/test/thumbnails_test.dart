import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:mobile/shared/services/thumbnails.dart';

void main() {
  test('a big photo becomes a 480px JPEG thumbnail', () {
    final photo = img.encodeJpg(img.Image(width: 1000, height: 1400));
    final thumb = makeThumbnail(photo)!;
    final decoded = img.decodeImage(thumb)!;
    expect(decoded.width, kThumbWidth);
    expect(decoded.height, 672); // keeps the shape
    expect(thumb.sublist(0, 2), [0xFF, 0xD8]); // JPEG
    expect(thumb.length, lessThan(photo.length));
  });

  test('a cut-out keeps its transparency (PNG)', () {
    final cutout = img.encodePng(
      img.Image(width: 1000, height: 1000, numChannels: 4),
    );
    final thumb = makeThumbnail(cutout)!;
    expect(thumb.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]); // PNG
    expect(img.decodeImage(thumb)!.hasAlpha, isTrue);
  });

  test('already small or not an image: no thumbnail', () {
    expect(
      makeThumbnail(img.encodeJpg(img.Image(width: 300, height: 400))),
      isNull,
    );
    expect(makeThumbnail(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('the file name for a photo is the same every time', () {
    const url = 'https://mediahub.boohoo.com/hzz11430_charcoal_xl?w=1000';
    expect(thumbName(url), thumbName(url));
    expect(thumbName(url), hasLength(16));
    expect(thumbName(url), isNot(thumbName('$url&x')));
  });

  test('finding a thumbnail is a plain file check', () {
    final dir = Directory.systemTemp.createTempSync('thumbs');
    addTearDown(() => dir.deleteSync(recursive: true));
    Thumbnails.useDirectory(dir);
    addTearDown(() => Thumbnails.useDirectory(null));
    const url = 'https://img/coat.png';
    expect(Thumbnails.find(url), isNull);
    File('${dir.path}/${thumbName(url)}.png').writeAsBytesSync([1]);
    expect(Thumbnails.find(url)!.path, endsWith('.png'));
    expect(
      Thumbnails.stale(Thumbnails.find(url)!, const Duration(days: 7)),
      isFalse,
    );
  });
}
