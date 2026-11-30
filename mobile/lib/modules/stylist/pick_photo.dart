import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../wardrobe/image_pick.dart';

enum PhotoPick { picked, cancelled, denied }

/// Camera or library (the wardrobe's chooser), telling a refused
/// permission apart from a cancel so the screen can offer Settings.
Future<(PhotoPick, PickedImage?)> pickStylistPhoto(BuildContext context) async {
  try {
    final photo = await pickWardrobeImage(context);
    return photo == null
        ? (PhotoPick.cancelled, null)
        : (PhotoPick.picked, photo);
  } on PlatformException catch (e) {
    // image_picker: photo_access_denied / camera_access_denied.
    if (e.code.contains('denied') || e.code.contains('access')) {
      return (PhotoPick.denied, null);
    }
    rethrow;
  }
}
