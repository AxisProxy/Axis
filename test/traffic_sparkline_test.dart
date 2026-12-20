import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:axis/widgets/traffic_sparkline.dart';

void main() {
  Widget wrap(Widget child, {Brightness brightness = Brightness.light}) {
    return MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.blue,
          brightness: brightness,
        ),
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(width: 240, child: child),
        ),
      ),
    );
  }

  testWidgets('renders disconnected empty sparkline in light theme', (tester) async {
    await tester.pumpWidget(
      wrap(
        const AxisTrafficSparkline(
          downSamples: [],
          upSamples: [],
          isConnected: false,
        ),
        brightness: Brightness.light,
      ),
    );
    expect(find.byType(AxisTrafficSparkline), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders active traffic samples in dark theme', (tester) async {
    await tester.pumpWidget(
      wrap(
        const AxisTrafficSparkline(
          downSamples: [0, 1200, 4800, 3200, 9600, 6400],
          upSamples: [0, 300, 800, 600, 1400, 900],
          isConnected: true,
          height: 40,
        ),
        brightness: Brightness.dark,
      ),
    );
    expect(find.byType(AxisTrafficSparkline), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders single sample safely without division by zero', (tester) async {
    await tester.pumpWidget(
      wrap(
        const AxisTrafficSparkline(
          downSamples: [1024],
          upSamples: [512],
          isConnected: true,
        ),
      ),
    );
    expect(find.byType(AxisTrafficSparkline), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
