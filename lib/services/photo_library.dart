import 'package:gal/gal.dart';

import 'live_camera_service.dart';

class PhotoSaveException implements Exception {
  const PhotoSaveException(this.message);

  final String message;

  @override
  String toString() => message;
}

String photoSaveErrorMessage(Object error) {
  if (error is PhotoSaveException) return error.message;
  if (error is GalException) {
    return switch (error.type) {
      GalExceptionType.permissionDenied =>
        'Photo access is required to save pictures. Allow it in Settings '
            'and try again.',
      GalExceptionType.notEnoughSpace =>
        'There is not enough storage space to save the photo.',
      GalExceptionType.notSupportedFormat =>
        'The camera returned an unsupported image format.',
      GalExceptionType.unexpected => 'The photo could not be saved. Try again.',
    };
  }
  return 'The photo could not be saved. Try again.';
}

abstract class PhotoLibrary {
  Future<void> save(CameraFrame frame);
}

class GalleryPhotoLibrary implements PhotoLibrary {
  const GalleryPhotoLibrary();

  @override
  Future<void> save(CameraFrame frame) async {
    if (frame.bytes.isEmpty) {
      throw const PhotoSaveException(
        'The camera returned an empty photo. Try again.',
      );
    }
    await Gal.putImageBytes(
      frame.bytes,
      name: 'aquasmart_${DateTime.now().millisecondsSinceEpoch}',
    );
  }
}
