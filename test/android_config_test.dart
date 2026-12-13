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

  test('cleartext traffic is disabled', () {
    expect(
      manifest(),
      isNot(contains('android:usesCleartextTraffic="true"')),
    );
  });

  test('iOS camera usage description is configured', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('NSCameraUsageDescription'));
    expect(plist, contains('tank photo'));
  });

  test('API key storage is excluded from device backups', () {
    expect(manifest(), contains('android:allowBackup="false"'));
  });

  test('notification icon exists', () {
    final icon = File('android/app/src/main/res/drawable/ic_stat_aqua.xml');
    expect(icon.existsSync(), isTrue);
    expect(icon.readAsStringSync(), contains('<vector'));
  });

  test('local notifications desugaring is enabled', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();

    expect(gradle, contains('isCoreLibraryDesugaringEnabled = true'));
    expect(gradle, contains('desugar_jdk_libs'));
    expect(gradle, contains('compileSdk = 37'));
  });
}
