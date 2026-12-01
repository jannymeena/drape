import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../shared/theme/app_palette.dart';
import '../../../shared/widgets/garment_placeholder.dart';
import '../../../shared/widgets/thumbnail_image.dart';

/// A wardrobe item's picture, as the card and the item screen show it.
///
/// - A ghost-mannequin shot (transparent) is laid whole on [backgroundAsset],
///   inside [shotPadding].
/// - The user's own photo fills the frame as it is: no background, no padding.
/// - While the mannequin shot is still being made ([processing]), the photo is
///   shown with a loading indicator over it.
/// - While a picture downloads, the card's own surface shows with a spinner
///   in it ([WardrobePictureLoading]) — never an empty space. A photo that
///   fails shows [BrokenImageTile]; [placeholder] is only for no photo.
class WardrobePicture extends StatelessWidget {
  const WardrobePicture({
    super.key,
    required this.imageUrl,
    required this.placeholder,
    this.mannequinShot = false,
    this.processing = false,
    this.backgroundAsset,
    this.shotPadding = EdgeInsets.zero,
    this.thumbnail = false,
  });

  final String? imageUrl;
  final Widget placeholder;
  final bool mannequinShot;
  final bool processing;
  final String? backgroundAsset;
  final EdgeInsets shotPadding;

  /// In a grid of many: use the small thumbnail kept on the phone (made
  /// after the first download). A single big picture uses the full photo.
  final bool thumbnail;

  Widget _image(
    String url, {
    required int? memCacheWidth,
    required BoxFit fit,
    required PlaceholderWidgetBuilder placeholder,
    required LoadingErrorWidgetBuilder errorWidget,
  }) => thumbnail
      ? ThumbnailImage(
          imageUrl: url,
          memCacheWidth: memCacheWidth,
          fit: fit,
          placeholder: placeholder,
          errorWidget: errorWidget,
        )
      : CachedNetworkImage(
          imageUrl: url,
          memCacheWidth: memCacheWidth,
          fadeInDuration: _fadeIn,
          fit: fit,
          placeholder: placeholder,
          errorWidget: errorWidget,
        );

  @override
  Widget build(BuildContext context) {
    final url = imageUrl;
    Widget picture;
    if (url == null) {
      picture = placeholder;
    } else if (mannequinShot) {
      picture = Stack(
        fit: StackFit.expand,
        children: [
          if (backgroundAsset != null)
            Image.asset(backgroundAsset!, fit: BoxFit.cover),
          Padding(
            padding: shotPadding,
            child: _Sized(
              (width) => _image(
                url,
                memCacheWidth: width,
                fit: BoxFit.contain,
                // The background is already the card; just the spinner.
                placeholder: (_, _) =>
                    const WardrobePictureLoading(surface: Colors.transparent),
                errorWidget: (_, _, _) => const BrokenImageTile(),
              ),
            ),
          ),
        ],
      );
    } else {
      picture = _Sized(
        (width) => _image(
          url,
          memCacheWidth: width,
          fit: BoxFit.cover,
          placeholder: (_, _) => const WardrobePictureLoading(),
          errorWidget: (_, _, _) => const BrokenImageTile(),
        ),
      );
    }
    if (!processing) return picture;
    return Stack(
      fit: StackFit.expand,
      children: [picture, const WardrobePictureProcessing()],
    );
  }
}

const _fadeIn = Duration(milliseconds: 150);

/// Decodes the picture at the size it's drawn (times the screen's pixel
/// ratio) rather than the photo's full size, so the in-memory image cache
/// holds a whole grid's worth and scrolling back doesn't decode again.
class _Sized extends StatelessWidget {
  const _Sized(this.builder);

  final Widget Function(int? width) builder;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => builder(
      box.maxWidth.isFinite && box.maxWidth > 0
          ? (box.maxWidth * MediaQuery.devicePixelRatioOf(context)).round()
          : null,
    ),
  );
}

/// A picture still loading: the card's surface, with a small spinner in
/// it, so the grid shows where each photo goes before it arrives. (From a
/// thumbnail on the phone it's gone before the eye notices.)
class WardrobePictureLoading extends StatelessWidget {
  const WardrobePictureLoading({super.key, this.surface});

  /// The placeholder's fill; the theme's warm ivory when null.
  final Color? surface;

  @override
  Widget build(BuildContext context) {
    final surface = this.surface ?? context.colors.ivoryWarm;
    return Semantics(
      label: 'Loading the picture',
      child: ColoredBox(
        color: surface,
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: context.colors.taupe,
            ),
          ),
        ),
      ),
    );
  }
}

/// The loading indicator laid over a photo while its mannequin shot is made.
class WardrobePictureProcessing extends StatelessWidget {
  const WardrobePictureProcessing({super.key});

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Preparing the picture',
      child: ColoredBox(
        color: context.colors.ivory.withValues(alpha: 0.45),
        child: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: context.colors.espresso,
            ),
          ),
        ),
      ),
    );
  }
}
