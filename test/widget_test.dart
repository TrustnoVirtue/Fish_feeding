import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:thesis_app_fish/main.dart';

void main() {
  testWidgets('renders fish tank dashboard', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('Fish Feeding Timer'), findsOneWidget);
    expect(find.text('Feed Fish'), findsOneWidget);
    expect(find.text('Water Status'), findsOneWidget);
  });
}
