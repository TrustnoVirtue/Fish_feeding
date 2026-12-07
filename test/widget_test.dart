import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:thesis_app_fish/app_theme.dart';
import 'package:thesis_app_fish/models/cloud_models.dart';
import 'package:thesis_app_fish/settings_page.dart';
import 'package:thesis_app_fish/services/tank_status.dart';
import 'package:thesis_app_fish/widgets/ai_orb.dart';
import 'package:thesis_app_fish/widgets/sensor_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  SensorStatus temperatureStatus({double value = 26.5}) {
    return TankStatusEvaluator.evaluate(
      temperature: SensorReading(value: value, updatedAt: DateTime.now()),
    ).temperature;
  }

  testWidgets('hero sensor card shows value, unit and status', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: SensorCard(
              status: temperatureStatus(),
              hero: true,
              sparkline: const [25.0, 26.0, 27.0],
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('26.5'), findsOneWidget);
    expect(find.text('°C'), findsOneWidget);
    expect(find.text('Optimal'), findsOneWidget);
    expect(find.text('TEMPERATURE'), findsOneWidget);
  });

  testWidgets('missing sensor is shown honestly', (tester) async {
    final status = TankStatusEvaluator.evaluate(
      temperature: SensorReading(value: 26.5, updatedAt: DateTime.now()),
    ).ph;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(body: SensorCard(status: status)),
      ),
    );
    await tester.pump();

    expect(find.text('N/A'), findsOneWidget);
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text('Waiting for data'), findsOneWidget);
  });

  testWidgets('settings shows the future feeder as disabled', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: const SettingsPage(uid: 'tankUid123'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Qwen3 0.6B'), findsOneWidget);
    expect(find.text('Connect to Fish Feeder'), findsOneWidget);
    expect(find.text('Soon to be added'), findsOneWidget);
    expect(find.text('tankUid123'), findsOneWidget);
  });

  testWidgets('AI orb is tappable and labelled', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.theme,
        home: Scaffold(
          body: Center(child: AiOrb(onTap: () => tapped = true)),
        ),
      ),
    );
    await tester.pump();

    expect(find.byTooltip('AI tank summary'), findsOneWidget);
    await tester.tap(find.byType(AiOrb));
    expect(tapped, isTrue);
  });
}
