import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

class GalleryPhoto {
  const GalleryPhoto({required this.bytes, required this.mimeType});

  final Uint8List bytes;
  final String mimeType;
}

class GalleryPhotoException implements Exception {
  const GalleryPhotoException(this.message);

  final String message;

  @override
  String toString() => message;
}

String galleryPhotoErrorMessage(Object error) {
  if (error is GalleryPhotoException) return error.message;
  if (error is PlatformException) {
    final code = error.code.toLowerCase();
    if (code.contains('access') ||
        code.contains('permission') ||
        code.contains('denied')) {
      return 'Photo access is required to choose a picture. Allow it in '
          'Settings and try again.';
    }
  }
  return 'Could not open your gallery. Try again.';
}

const Set<String> _supportedMimeTypes = {
  'image/jpeg',
  'image/png',
  'image/webp',
  'image/heic',
  'image/heif',
};

String galleryImageMimeType(XFile file) {
  final declared = file.mimeType;
  if (declared != null && _supportedMimeTypes.contains(declared)) {
    return declared;
  }
  final name = file.path.isNotEmpty ? file.path : file.name;
  final lower = name.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.heic')) return 'image/heic';
  if (lower.endsWith('.heif')) return 'image/heif';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) {
    return 'image/jpeg';
  }
  throw const GalleryPhotoException(
    'Choose a JPEG, PNG, WEBP, HEIC or HEIF image.',
  );
}

abstract class GalleryPicker {
  Future<GalleryPhoto?> pickPhoto();
}

class DeviceGalleryPicker implements GalleryPicker {
  DeviceGalleryPicker({ImagePicker? picker})
      : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<GalleryPhoto?> pickPhoto() async {
    final file = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 90,
      maxWidth: 2048,
      maxHeight: 2048,
      requestFullMetadata: false,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) {
      throw const GalleryPhotoException(
        'That photo is empty. Choose another image.',
      );
    }
    return GalleryPhoto(bytes: bytes, mimeType: galleryImageMimeType(file));
  }
}
