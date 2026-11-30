import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// Thumbnail width in pixels: a 2-up grid card is ~180pt wide, so this is
/// crisp up to ~2.6x screens while a fraction of a 1000px photo.
const kThumbWidth = 480;

/// Thumbnails nobody has looked at for this long are cleared out.
const _keepFor = Duration(days: 60);

/// The thumbnail of [bytes] — [kThumbWidth] wide, PNG when the photo has
/// transparency (cut-outs), else JPEG — or null when it can't be decoded or
/// is already that small. Pure, so it runs in a background isolate.
Uint8List? makeThumbnail(Uint8List bytes) {
  img.Image? decoded;
  try {
    decoded = img.decodeImage(bytes);
  } catch (_) {
    return null;
  }
  if (decoded == null || decoded.width <= kThumbWidth) return null;
  final small = img.copyResize(
    decoded,
    width: kThumbWidth,
    interpolation: img.Interpolation.average,
  );
  return decoded.hasAlpha
      ? img.encodePng(small, level: 6)
      : img.encodeJpg(small, quality: 82);
}

/// A stable file name for [url] (FNV-1a 64-bit, hex): the same every run,
/// so finding a photo's thumbnail is a plain file check, no lookup table.
String thumbName(String url) {
  var hash = 0xcbf29ce484222325;
  for (final b in utf8.encode(url)) {
    hash ^= b;
    hash = (hash * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
  }
  return hash.toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

/// Small copies of photos in their own folder on the phone. Finding one is
/// synchronous (a file check), so a grid draws them on its first frame;
/// making one happens once per photo, off the UI thread.
class Thumbnails {
  Thumbnails._();

  static Directory? _dir;
  static final _pending = <String, Future<void>>{};

  /// Sets up the folder (once, at start-up) and clears out old thumbnails
  /// in the background. Until it's done, photos show at full size.
  static Future<void> init() async {
    try {
      final base = await getApplicationCacheDirectory();
      final dir = Directory('${base.path}/thumbnails');
      await dir.create(recursive: true);
      _dir = dir;
      unawaited(_prune(dir));
    } catch (_) {
      // No thumbnails this run (tests, odd platforms): full photos show.
    }
  }

  static Future<void> _prune(Directory dir) async {
    final cutoff = DateTime.now().subtract(_keepFor);
    await for (final f in dir.list()) {
      if (f is File && (await f.lastModified()).isBefore(cutoff)) {
        await f.delete().catchError((_) => f);
      }
    }
  }

  static File? _at(String url, String ext) {
    final dir = _dir;
    return dir == null ? null : File('${dir.path}/${thumbName(url)}.$ext');
  }

  /// [url]'s thumbnail if one has been made, else null. Synchronous.
  static File? find(String url) {
    for (final ext in const ['jpg', 'png']) {
      final f = _at(url, ext);
      if (f != null && f.existsSync()) return f;
    }
    return null;
  }

  /// Whether [file] is older than [maxAge] (made again in the background,
  /// still shown meanwhile).
  static bool stale(File file, Duration maxAge) =>
      DateTime.now().difference(file.lastModifiedSync()) > maxAge;

  /// Makes [url]'s thumbnail from the full photo — through [source], the
  /// cache the full photo is shown from, so it isn't fetched twice — off the
  /// UI thread. Once at a time per photo; failures are ignored (the full
  /// photo keeps being used).
  static Future<void> make(String url, {BaseCacheManager? source}) {
    if (_dir == null) return Future.value();
    return _pending.putIfAbsent(url, () async {
      try {
        final full = await (source ?? DefaultCacheManager()).getSingleFile(url);
        final bytes = await full.readAsBytes();
        final thumb = await compute(makeThumbnail, bytes) ?? bytes;
        final png = thumb.length > 4 && thumb[0] == 0x89 && thumb[1] == 0x50;
        final target = _at(url, png ? 'png' : 'jpg')!;
        // Write then rename, so a half-written file is never picked up.
        final tmp = File('${target.path}.part');
        await tmp.writeAsBytes(thumb, flush: true);
        await tmp.rename(target.path);
        // Only one format per photo.
        await _at(url, png ? 'jpg' : 'png')!.delete().catchError((e) => target);
      } catch (_) {
        // Offline, undecodable … the full photo still shows.
      } finally {
        _pending.remove(url);
      }
    });
  }

  @visibleForTesting
  static void useDirectory(Directory? dir) => _dir = dir;
}
