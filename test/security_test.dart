import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/services/rtdb_service.dart';
import 'package:thesis_app_fish/services/tank_status.dart';

List<File> _dartFiles(String directory) => Directory(directory)
    .listSync(recursive: true)
    .whereType<File>()
    .where((file) => file.path.endsWith('.dart'))
    .toList();

void main() {
  final millis = DateTime(2026, 1, 1).millisecondsSinceEpoch;

  group('secrets are not committed', () {
    test('lib sources contain no credential-like literals', () {
      final files = _dartFiles('lib');
      expect(files, isNotEmpty);
      final patterns = <RegExp>[
        RegExp(r'hf_[A-Za-z0-9]{10,}'),
        RegExp(r'AIza[0-9A-Za-z_-]{20,}'),
        RegExp(r'BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY'),
        RegExp(r'private_key'),
        RegExp(r'client_secret'),
      ];
      for (final file in files) {
        final source = file.readAsStringSync();
        for (final pattern in patterns) {
          expect(
            source,
            isNot(matches(pattern)),
            reason: '${file.path} contains a credential-like string',
          );
        }
      }
    });

    test('Firebase and signing secrets are gitignored', () {
      final gitignore = File('.gitignore').readAsStringSync();
      expect(gitignore, contains('android/app/google-services.json'));
      expect(gitignore, contains('**/GoogleService-Info.plist'));
      expect(gitignore, contains('*.jks'));
      expect(gitignore, contains('key.properties'));
    });
  });

  group('RTDB paths are tenant-isolated', () {
    const uid = 'ownerUid123';
    final paths = <String, String>{
      'user': RtdbPaths.user(uid),
      'temperature': RtdbPaths.sensorCurrent(uid, SensorKind.temperature),
      'temperatureHistory':
          RtdbPaths.sensorHistory(uid, SensorKind.temperature),
      'ph': RtdbPaths.phCurrent(uid),
      'turbidity': RtdbPaths.turbidityCurrent(uid),
      'schedules': RtdbPaths.schedules(uid),
      'logs': RtdbPaths.logs(uid),
      'command': RtdbPaths.command(uid),
      'alerts': RtdbPaths.alerts(uid),
    };

    test('every path is under users/{uid}', () {
      paths.forEach((name, path) {
        expect(path, startsWith('users/$uid'), reason: name);
        expect(path, isNot(contains('/local')), reason: name);
      });
    });

    test('pH path keeps the ESP32 contract casing', () {
      expect(RtdbPaths.phCurrent(uid), 'users/$uid/sensors/pH/current');
      expect(
        RtdbPaths.turbidityCurrent(uid),
        'users/$uid/sensors/turbidity/current',
      );
    });

    test('invalid UIDs cannot escape the user node', () {
      final builders = <String Function(String)>[
        RtdbPaths.user,
        (uid) => RtdbPaths.sensorCurrent(uid, SensorKind.temperature),
        (uid) => RtdbPaths.sensorHistory(uid, SensorKind.temperature),
        RtdbPaths.phCurrent,
        RtdbPaths.turbidityCurrent,
        RtdbPaths.schedules,
        RtdbPaths.logs,
        RtdbPaths.command,
        RtdbPaths.alerts,
      ];
      for (final bad in ['', 'a/b', r'a\b', 'a..b']) {
        for (final build in builders) {
          expect(() => build(bad), throwsArgumentError, reason: 'uid=$bad');
        }
      }
    });

    test('source has no legacy users/local writes', () {
      for (final file in _dartFiles('lib')) {
        expect(
          file.readAsStringSync(),
          isNot(contains('users/local')),
          reason: file.path,
        );
      }
    });

    test('documented rules require the owner to be authenticated', () {
      final readme = File('README.md').readAsStringSync();
      expect(readme, contains(r'auth != null && auth.uid == $uid'));
    });
  });

  group('untrusted payloads are rejected', () {
    test('sensor parser rejects malformed values', () {
      expect(
        SensorReading.fromMap({'value': 'bad', 'updatedAt': millis}),
        isNull,
      );
      expect(
        SensorReading.fromMap({'value': double.nan, 'updatedAt': millis}),
        isNull,
      );
      expect(SensorReading.fromMap({'value': 25.0}), isNull);
      expect(
        SensorReading.fromMap({'value': 25.0, 'updatedAt': 'yesterday'}),
        isNull,
      );

      final parsed = SensorReading.fromMap({
        'value': '27.3',
        'updatedAt': millis,
      });
      expect(parsed, isNotNull);
      expect(parsed!.value, 27.3);
    });

    test('alert parser rejects empty messages and defaults to unseen', () {
      expect(
        AlertItem.fromEntry('k', {'at': millis, 'message': ''}),
        isNull,
      );
      expect(AlertItem.fromEntry('k', {'message': 'orphan'}), isNull);
      final alert = AlertItem.fromEntry('k', {
        'at': millis,
        'message': 'Tank warning',
        'type': 'info',
      });
      expect(alert, isNotNull);
      expect(alert!.seen, isFalse);
    });

    test('schedule parser rejects non-numeric time and missing timestamp', () {
      expect(
        CloudSchedule.fromMap({
          'hour': '07',
          'minute': 30,
          'portion': 1.0,
          'createdAt': millis,
        }),
        isNull,
      );
      expect(
        CloudSchedule.fromMap({'hour': 7, 'minute': 30, 'portion': 1.0}),
        isNull,
      );
    });

    test('dormant feeder models still round-trip millis', () {
      final schedule = CloudSchedule(
        hour: 7,
        minute: 30,
        portion: 0.6,
        enabled: true,
        createdBy: 'app',
        createdAt: DateTime.fromMillisecondsSinceEpoch(millis),
      );
      final scheduleMap = schedule.toMap();
      expect(scheduleMap['createdAt'], isA<int>());
      expect(
        CloudSchedule.fromMap(Map<dynamic, dynamic>.from(scheduleMap))?.hour,
        7,
      );

      final log = CloudFeedLog(
        fedAt: DateTime.fromMillisecondsSinceEpoch(millis),
        source: 'manual',
        portion: 1.0,
      );
      expect(log.toMap()['fedAt'], isA<int>());
      expect(
        CloudFeedLog.fromMap({
          'fedAt': log.fedAt.toIso8601String(),
          'source': 'schedule',
          'portion': 0.6,
        })?.portion,
        0.6,
      );
    });
  });

  group('tank thresholds stay bounded', () {
    test('extreme and non-finite values never read as healthy', () {
      final now = DateTime(2026, 1, 1, 12);
      for (final value in [-100.0, 0.0, 100.0, double.nan, double.infinity]) {
        final reading = SensorReading(value: value, updatedAt: now);
        final status = TankStatusEvaluator.evaluate(
          temperature: reading,
          ph: reading,
          turbidity: reading,
          now: now,
        );
        expect(
          status.level,
          isNot(StatusLevel.good),
          reason: '$value',
        );
      }
    });
  });
}
