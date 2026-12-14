import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:thesis_app_fish/services/gallery_picker.dart';

void main() {
  test('gallery mime types follow the file extension', () {
    expect(galleryImageMimeType(XFile('tank.JPG')), 'image/jpeg');
    expect(galleryImageMimeType(XFile('tank.jpeg')), 'image/jpeg');
    expect(galleryImageMimeType(XFile('tank.PNG')), 'image/png');
    expect(galleryImageMimeType(XFile('tank.webp')), 'image/webp');
    expect(galleryImageMimeType(XFile('tank.heic')), 'image/heic');
    expect(galleryImageMimeType(XFile('tank.heif')), 'image/heif');
  });

  test('unsupported gallery files are rejected', () {
    expect(
      () => galleryImageMimeType(XFile('tank.bmp')),
      throwsA(isA<GalleryPhotoException>()),
    );
  });

  test('gallery permission errors are explained', () {
    expect(
      galleryPhotoErrorMessage(
        PlatformException(code: 'photo_access_denied'),
      ),
      contains('Photo access is required'),
    );
    expect(
      galleryPhotoErrorMessage(Exception('unexpected')),
      'Could not open your gallery. Try again.',
    );
  });
}
