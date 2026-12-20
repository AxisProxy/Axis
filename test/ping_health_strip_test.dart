import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:axis/widgets/ping_health_strip.dart';

void main() {
  test('PingHealthSummary categorizes latency buckets accurately', () {
    final summary = PingHealthSummary.fromMap({
      'fast1': 40,
      'fast2': 149,
      'mid1': 150,
      'mid2': 349,
      'slow1': 350,
      'off1': 0,
      'off2': -1,
      'untested': null,
    });
    expect(summary.fast, 2);
    expect(summary.medium, 2);
    expect(summary.slow, 1);
    expect(summary.offline, 2);
    expect(summary.total, 7);
  });

  testWidgets('renders compact strip when pings exist', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        ),
        home: const Scaffold(
          body: Padding(
            padding: EdgeInsets.all(16),
            child: AxisPingHealthStrip(
              pingByServer: {'a': 50, 'b': 220, 'c': 480, 'd': 0},
            ),
          ),
        ),
      ),
    );
    expect(find.text('1 <150ms'), findsOneWidget);
    expect(find.text('1 150-349ms'), findsOneWidget);
    expect(find.text('1 ≥350ms'), findsOneWidget);
    expect(find.text('1 off'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('PingHealthSummary.matches filters latency buckets accurately', () {
    expect(PingHealthSummary.matches(50, PingHealthFilter.fast), isTrue);
    expect(PingHealthSummary.matches(150, PingHealthFilter.fast), isFalse);
    expect(PingHealthSummary.matches(200, PingHealthFilter.medium), isTrue);
    expect(PingHealthSummary.matches(350, PingHealthFilter.slow), isTrue);
    expect(PingHealthSummary.matches(0, PingHealthFilter.offline), isTrue);
    expect(PingHealthSummary.matches(null, PingHealthFilter.fast), isFalse);
    expect(PingHealthSummary.matches(null, PingHealthFilter.all), isTrue);
  });

  testWidgets('toggling chip calls onFilterChanged and clears when tapped again', (tester) async {
    PingHealthFilter selected = PingHealthFilter.all;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          return MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: AxisPingHealthStrip(
                  pingByServer: const {'a': 50, 'b': 220},
                  selectedFilter: selected,
                  onFilterChanged: (next) => setState(() => selected = next),
                ),
              ),
            ),
          );
        },
      ),
    );
    await tester.tap(find.text('1 <150ms'));
    await tester.pump();
    expect(selected, PingHealthFilter.fast);

    await tester.tap(find.text('1 <150ms'));
    await tester.pump();
    expect(selected, PingHealthFilter.all);
  });

  testWidgets('hides strip when map is empty or only nulls', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: AxisPingHealthStrip(pingByServer: {'a': null}),
        ),
      ),
    );
    expect(find.byType(ClipRRect), findsNothing);
  });
}
