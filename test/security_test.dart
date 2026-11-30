import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/services/feeding_intelligence.dart';
import 'package:thesis_app_fish/services/rtdb_service.dart';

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
      'temperatureCurrent': RtdbPaths.temperatureCurrent(uid),
      'temperatureHistory': RtdbPaths.temperatureHistory(uid),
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

    test('invalid UIDs cannot escape the user node', () {
      final builders = <String Function(String)>[
        RtdbPaths.user,
        RtdbPaths.temperatureCurrent,
        RtdbPaths.temperatureHistory,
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
    test('temperature parser rejects malformed values', () {
      expect(
        TemperatureReading.fromMap({'value': 'bad', 'updatedAt': millis}),
        isNull,
      );
      expect(
        TemperatureReading.fromMap({'value': double.nan, 'updatedAt': millis}),
        isNull,
      );
      expect(TemperatureReading.fromMap({'value': 25.0}), isNull);
      expect(
        TemperatureReading.fromMap({'value': 25.0, 'updatedAt': 'yesterday'}),
        isNull,
      );
    });

    test('alert parser rejects empty messages and defaults to unseen', () {
      expect(
        AlertItem.fromEntry('k', {'at': millis, 'message': ''}),
        isNull,
      );
      expect(AlertItem.fromEntry('k', {'message': 'orphan'}), isNull);
      final alert = AlertItem.fromEntry('k', {
        'at': millis,
        'message': 'Feed skipped',
        'type': 'feed_skipped',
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
  });

  group('feeding decisions stay within safe bounds', () {
    test('portion is always a fraction from 0 to 1', () {
      for (final temp in [
        -100.0,
        0.0,
        19.9,
        22.0,
        23.0,
        26.0,
        29.0,
        31.0,
        33.0,
        100.0,
        double.nan,
      ]) {
        for (final rate in [null, -10.0, 0.0, 3.0]) {
          final decision = FeedingIntelligence.evaluate(
            temp,
            deltaPerHour: rate,
          );
          expect(decision.portion, inInclusiveRange(0.0, 1.0));
        }
      }
    });

    test('critical temperatures never dispense food', () {
      for (final temp in [-50.0, 19.9, 32.1, 99.0]) {
        expect(
          FeedingIntelligence.evaluate(temp).shouldFeed,
          isFalse,
          reason: '$temp C',
        );
      }
    });
  });
}
