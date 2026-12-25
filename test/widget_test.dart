// Smoke test sederhana: pastikan aplikasi bisa ter-build dan MaterialApp tampil.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:goose_mobile/main.dart';

void main() {
  testWidgets('Aplikasi ter-render dengan MaterialApp', (WidgetTester tester) async {
    await tester.pumpWidget(const GooseMobileApp());
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
