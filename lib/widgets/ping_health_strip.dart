import 'package:material_ui/material_ui.dart';
import '../theme/m3_tokens.dart';

class PingHealthSummary {
  final int fast;
  final int medium;
  final int slow;
  final int offline;

  const PingHealthSummary({
    required this.fast,
    required this.medium,
    required this.slow,
    required this.offline,
  });

  int get total => fast + medium + slow + offline;

  static PingHealthSummary fromMap(Map<String, int?> pingByServer) {
    var fast = 0;
    var medium = 0;
    var slow = 0;
    var offline = 0;
    for (final ms in pingByServer.values) {
      if (ms == null) continue;
      if (ms <= 0) {
        offline++;
      } else if (ms < 150) {
        fast++;
      } else if (ms < 350) {
        medium++;
      } else {
        slow++;
      }
    }
    return PingHealthSummary(
      fast: fast,
      medium: medium,
      slow: slow,
      offline: offline,
    );
  }
}

/// Compact horizontal bar showing latency health distribution across pinged servers.
class AxisPingHealthStrip extends StatelessWidget {
  final Map<String, int?> pingByServer;

  const AxisPingHealthStrip({
    super.key,
    required this.pingByServer,
  });

  @override
  Widget build(BuildContext context) {
    final summary = PingHealthSummary.fromMap(pingByServer);
    if (summary.total == 0) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    const fastColor = Color(0xFF4CAF50);
    const mediumColor = Color(0xFFFFB300);
    final slowColor = cs.error;
    final offlineColor = cs.outlineVariant;

    Widget chip(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: textTheme.labelSmall?.copyWith(
            color: cs.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: MdShape.fullRadius,
          child: SizedBox(
            height: 6,
            child: Row(
              children: [
                if (summary.fast > 0)
                  Expanded(
                    flex: summary.fast,
                    child: const ColoredBox(color: fastColor),
                  ),
                if (summary.medium > 0)
                  Expanded(
                    flex: summary.medium,
                    child: const ColoredBox(color: mediumColor),
                  ),
                if (summary.slow > 0)
                  Expanded(
                    flex: summary.slow,
                    child: ColoredBox(color: slowColor),
                  ),
                if (summary.offline > 0)
                  Expanded(
                    flex: summary.offline,
                    child: ColoredBox(color: offlineColor),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            if (summary.fast > 0) chip(fastColor, '${summary.fast} <150ms'),
            if (summary.medium > 0) chip(mediumColor, '${summary.medium} 150-349ms'),
            if (summary.slow > 0) chip(slowColor, '${summary.slow} ≥350ms'),
            if (summary.offline > 0) chip(offlineColor, '${summary.offline} off'),
          ],
        ),
      ],
    );
  }
}
