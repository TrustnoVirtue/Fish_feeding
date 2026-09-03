import 'package:flutter_test/flutter_test.dart';
import 'package:thesis_app_fish/main.dart';
import 'package:thesis_app_fish/models/dashboard_models.dart';
import 'package:flutter/material.dart';

void main() {
  testWidgets('renders dashboard cards without Firebase', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: DashboardCard(
            data: DashboardCardData(
              title: 'Fish Feeding Timer',
              icon: Icons.timer,
              content: '2 saved schedules',
            ),
          ),
        ),
      ),
    );

    expect(find.text('Fish Feeding Timer'), findsOneWidget);
    expect(find.text('2 saved schedules'), findsOneWidget);
  });

  testWidgets('renders feed action card', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardCard(
            data: const DashboardCardData(
              title: 'Feed Fish',
              icon: Icons.restaurant,
              content: 'No recent feed',
              cardType: TankCardType.action,
            ),
            onActionPressed: () {},
          ),
        ),
      ),
    );

    expect(find.text('Feed Fish'), findsOneWidget);
    expect(find.text('Feed Now'), findsOneWidget);
  });

  testWidgets('renders water preview', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: WaterStatusPreviewCard(
            metrics: const [
              WaterMetricData(label: 'Temp', value: '26.5°C', icon: Icons.thermostat),
              WaterMetricData(label: 'pH', value: 'N/A', icon: Icons.science),
              WaterMetricData(label: 'Turbidity', value: 'N/A', icon: Icons.water_drop),
              WaterMetricData(label: 'Quality', value: 'Good', icon: Icons.health_and_safety),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Water Status'), findsOneWidget);
    expect(find.text('26.5°C'), findsOneWidget);
  });
}
