import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  String manifest() =>
      File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  test('foreground service declares dataSync type', () {
    final xml = manifest();

    expect(xml, contains('android.permission.FOREGROUND_SERVICE'));
    expect(xml, contains('android.permission.FOREGROUND_SERVICE_DATA_SYNC'));
    expect(
      xml,
      contains(
        'android:name="androidx.work.impl.foreground.SystemForegroundService"',
      ),
    );
    expect(xml, contains('android:foregroundServiceType="dataSync"'));
  });

  test('notifications and app label are configured', () {
    final xml = manifest();

    expect(xml, contains('android.permission.POST_NOTIFICATIONS'));
    expect(xml, contains('android:label="AquaSmart"'));
  });

  test('notification icon exists', () {
    final icon =
        File('android/app/src/main/res/drawable/ic_stat_aqua.xml');
    expect(icon.existsSync(), isTrue);
    expect(icon.readAsStringSync(), contains('<vector'));
  });

  test('local notifications desugaring is enabled', () {
    final gradle =
        File('android/app/build.gradle.kts').readAsStringSync();

    expect(gradle, contains('isCoreLibraryDesugaringEnabled = true'));
    expect(gradle, contains('desugar_jdk_libs'));
    expect(gradle, contains('compileSdk = 37'));
  });
}
