import 'package:material_ui/material_ui.dart';
import '../theme/m3_tokens.dart';

enum PingHealthFilter { all, fast, medium, slow, offline }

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

  static bool matches(int? ms, PingHealthFilter filter) {
    if (filter == PingHealthFilter.all) return true;
    if (ms == null) return false;
    return switch (filter) {
      PingHealthFilter.all => true,
      PingHealthFilter.fast => ms > 0 && ms < 150,
      PingHealthFilter.medium => ms >= 150 && ms < 350,
      PingHealthFilter.slow => ms >= 350,
      PingHealthFilter.offline => ms <= 0,
    };
  }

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
  final PingHealthFilter selectedFilter;
  final ValueChanged<PingHealthFilter>? onFilterChanged;

  const AxisPingHealthStrip({
    super.key,
    required this.pingByServer,
    this.selectedFilter = PingHealthFilter.all,
    this.onFilterChanged,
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

    Widget chip(Color color, String label, PingHealthFilter filter) {
      final isSelected = selectedFilter == filter;
      final content = Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: isSelected
              ? color.withValues(alpha: 0.18)
              : Colors.transparent,
          borderRadius: MdShape.fullRadius,
          border: Border.all(
            color: isSelected
                ? color.withValues(alpha: 0.85)
                : cs.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(
              label,
              style: textTheme.labelSmall?.copyWith(
                color: isSelected ? cs.onSurface : cs.onSurfaceVariant,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ],
        ),
      );
      if (onFilterChanged == null) return content;
      return InkWell(
        borderRadius: MdShape.fullRadius,
        onTap: () => onFilterChanged!(
          isSelected ? PingHealthFilter.all : filter,
        ),
        child: content,
      );
    }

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
                    child: ColoredBox(
                      color: selectedFilter == PingHealthFilter.all ||
                              selectedFilter == PingHealthFilter.fast
                          ? fastColor
                          : fastColor.withValues(alpha: 0.25),
                    ),
                  ),
                if (summary.medium > 0)
                  Expanded(
                    flex: summary.medium,
                    child: ColoredBox(
                      color: selectedFilter == PingHealthFilter.all ||
                              selectedFilter == PingHealthFilter.medium
                          ? mediumColor
                          : mediumColor.withValues(alpha: 0.25),
                    ),
                  ),
                if (summary.slow > 0)
                  Expanded(
                    flex: summary.slow,
                    child: ColoredBox(
                      color: selectedFilter == PingHealthFilter.all ||
                              selectedFilter == PingHealthFilter.slow
                          ? slowColor
                          : slowColor.withValues(alpha: 0.25),
                    ),
                  ),
                if (summary.offline > 0)
                  Expanded(
                    flex: summary.offline,
                    child: ColoredBox(
                      color: selectedFilter == PingHealthFilter.all ||
                              selectedFilter == PingHealthFilter.offline
                          ? offlineColor
                          : offlineColor.withValues(alpha: 0.25),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (summary.fast > 0)
              chip(fastColor, '${summary.fast} <150ms', PingHealthFilter.fast),
            if (summary.medium > 0)
              chip(
                mediumColor,
                '${summary.medium} 150-349ms',
                PingHealthFilter.medium,
              ),
            if (summary.slow > 0)
              chip(slowColor, '${summary.slow} ≥350ms', PingHealthFilter.slow),
            if (summary.offline > 0)
              chip(offlineColor, '${summary.offline} off', PingHealthFilter.offline),
          ],
        ),
      ],
    );
  }
}
