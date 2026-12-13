import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thesis_app_fish/app_theme.dart';
import 'package:thesis_app_fish/first_run_permissions.dart';
import 'package:thesis_app_fish/services/app_preferences.dart';

Future<void> _pumpSheet(
  WidgetTester tester, {
  required Future<bool> Function() enabled,
  required Future<bool> Function() request,
}) {
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.theme,
      home: Scaffold(
        body: FirstRunPermissionsSheet(
          notificationsEnabled: enabled,
          requestNotifications: request,
        ),
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('lists permissions and explains the phone camera',
      (tester) async {
    await _pumpSheet(
      tester,
      enabled: () async => false,
      request: () async => false,
    );
    await tester.pump();

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Tank camera'), findsOneWidget);
    expect(find.text('Background alerts'), findsOneWidget);
    expect(find.text('ON DEMAND'), findsOneWidget);
    expect(find.textContaining('phone camera'), findsOneWidget);
    expect(find.text('NEEDED'), findsOneWidget);
  });

  testWidgets('requests notifications and reflects the result', (tester) async {
    var requested = false;
    await _pumpSheet(
      tester,
      enabled: () async => false,
      request: () async {
        requested = true;
        return true;
      },
    );
    await tester.pump();

    await tester.tap(find.text('Allow'));
    await tester.pump();

    expect(requested, isTrue);
    expect(find.text('ENABLED'), findsOneWidget);
    expect(find.text('Allow'), findsNothing);
  });

  testWidgets('explains a denied notification request', (tester) async {
    await _pumpSheet(
      tester,
      enabled: () async => false,
      request: () async => false,
    );
    await tester.pump();

    await tester.tap(find.text('Allow'));
    await tester.pump();

    expect(find.text('DENIED'), findsOneWidget);
    expect(find.textContaining('Android Settings'), findsOneWidget);
  });

  test('the onboarding flag is persisted', () async {
    expect(await AppPreferences.permissionOnboardingSeen(), isFalse);

    await AppPreferences.setPermissionOnboardingSeen();

    expect(await AppPreferences.permissionOnboardingSeen(), isTrue);
  });
}
