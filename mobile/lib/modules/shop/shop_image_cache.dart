import 'package:flutter_cache_manager/flutter_cache_manager.dart';

/// Product photos on the Shop tab, kept on disk so they aren't downloaded
/// again every visit. A photo is shown from the cache straight away; once
/// it is a week old the cache fetches it again in the background and the
/// card swaps to the fresh copy (whatever the retailer's CDN headers say).
/// Photos nobody has looked at for a month are cleared out.
final shopImageCache = CacheManager(
  Config(
    'shop_product_images',
    stalePeriod: const Duration(days: 30),
    maxNrOfCacheObjects: 800,
    fileService: _WeeklyFileService(),
  ),
);

class _WeeklyFileService extends HttpFileService {
  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async => _Weekly(await super.get(url, headers: headers));
}

class _Weekly implements FileServiceResponse {
  _Weekly(this._r);

  final FileServiceResponse _r;

  @override
  DateTime get validTill => DateTime.now().add(const Duration(days: 7));

  @override
  Stream<List<int>> get content => _r.content;

  @override
  int? get contentLength => _r.contentLength;

  @override
  int get statusCode => _r.statusCode;

  @override
  String? get eTag => _r.eTag;

  @override
  String get fileExtension => _r.fileExtension;
}
