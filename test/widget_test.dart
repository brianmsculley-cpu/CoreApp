// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';

import 'package:core_app/main.dart';

void main() {
  testWidgets('Hockey Stats App smoke test', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    await tester.pumpWidget(const HockeyStatsApp());

    // Verify that the app loads with the correct title
    expect(find.text('Hockey Stats'), findsOneWidget);
    expect(find.text('Rink'), findsOneWidget);
    expect(find.text('Roster'), findsOneWidget);
    expect(find.text('Opponents'), findsOneWidget);
    expect(find.text('Season'), findsOneWidget);
  });
}
