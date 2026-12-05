import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('WorkManager foreground service declares dataSync type', () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

    expect(manifest, contains('android.permission.FOREGROUND_SERVICE'));
    expect(
      manifest,
      contains('android.permission.FOREGROUND_SERVICE_DATA_SYNC'),
    );
    expect(
      manifest,
      contains('android:name="androidx.work.impl.foreground.SystemForegroundService"'),
    );
    expect(manifest, contains('android:foregroundServiceType="dataSync"'));
  });
}
