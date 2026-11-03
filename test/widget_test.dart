import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';

import 'package:smart_home_app/main.dart';

void main() {
  testWidgets('Smart Home App launches successfully',
      (WidgetTester tester) async {
    await tester.pumpWidget(const SmartHomeApp());

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}