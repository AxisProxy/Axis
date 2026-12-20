import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core_service.dart';
import '../localization.dart';
import '../services/monitor_aggregator.dart';
import '../theme/m3_tokens.dart';

class LiveMonitorDialog extends StatefulWidget {
  final CoreService coreService;
  final AxisStrings strings;
  final bool isConnected;
  final String? monoFontFamily;
  final Future<void> Function(String ruleLine)? onAddQuickRule;

  const LiveMonitorDialog({
    super.key,
    required this.coreService,
    required this.strings,
    required this.isConnected,
    this.monoFontFamily,
    this.onAddQuickRule,
  });

  @override
  State<LiveMonitorDialog> createState() => _LiveMonitorDialogState();
}

class _LiveMonitorDialogState extends State<LiveMonitorDialog> {
  final TextEditingController _searchController = TextEditingController();
  int _tab = 0;
  bool _showTopBreakdown = false;
  bool _paused = false;
  String _logLevelFilter = 'all';
  MihomoConnectionsSnapshot _snapshot = const MihomoConnectionsSnapshot(
    downloadTotal: 0,
    uploadTotal: 0,
    connections: [],
  );
  final List<MihomoLogEntry> _logs = [];
  StreamSubscription<MihomoConnectionsSnapshot>? _connSub;
  StreamSubscription<MihomoLogEntry>? _logSub;

  @override
  void initState() {
    super.initState();
    if (widget.isConnected) {
      _startStreams();
    }
  }

  void _startStreams() {
    _connSub?.cancel();
    _logSub?.cancel();
    _connSub = widget.coreService.connectionsStream().listen((snap) {
      if (!mounted || _paused) return;
      setState(() => _snapshot = snap);
    });
    _logSub = widget.coreService.logsStream().listen((entry) {
      if (!mounted || _paused) return;
      setState(() {
        _logs.insert(0, entry);
        if (_logs.length > 250) {
          _logs.removeRange(250, _logs.length);
        }
      });
    });
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _logSub?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  Color _routeBg(String route, ColorScheme cs) {
    final upper = route.toUpperCase();
    if (upper.contains('REJECT')) return cs.errorContainer;
    if (upper.contains('DIRECT')) return cs.secondaryContainer;
    return cs.primaryContainer;
  }

  Color _routeFg(String route, ColorScheme cs) {
    final upper = route.toUpperCase();
    if (upper.contains('REJECT')) return cs.onErrorContainer;
    if (upper.contains('DIRECT')) return cs.onSecondaryContainer;
    return cs.onPrimaryContainer;
  }

  Future<void> _closeAll() async {
    final ok = await widget.coreService.closeAllConnections();
    if (!mounted) return;
    if (ok) {
      setState(() {
        _snapshot = MihomoConnectionsSnapshot(
          downloadTotal: _snapshot.downloadTotal,
          uploadTotal: _snapshot.uploadTotal,
          connections: const [],
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.strings.connectionsClosed)),
      );
    }
  }

  Future<void> _addQuickRule(String rule) async {
    final cb = widget.onAddQuickRule;
    if (cb == null) return;
    await cb(rule);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${widget.strings.quickRuleAdded}: $rule')),
    );
  }

  Future<void> _showConnectionDetails(MihomoConnectionInfo conn) async {
    final s = widget.strings;
    final hostLabel = conn.port.isNotEmpty
        ? '${conn.host}:${conn.port}'
        : conn.host;
    final routeLabel = conn.chains.isNotEmpty
        ? conn.chains.reversed.join(' → ')
        : 'DIRECT';

    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        final textTheme = Theme.of(ctx).textTheme;
        Widget metaRow(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 92,
                child: Text(
                  label,
                  style: textTheme.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
              Expanded(
                child: SelectableText(
                  value,
                  style: textTheme.bodySmall?.copyWith(
                    fontFamily: widget.monoFontFamily,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );

        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: MdShape.extraLargeRadius),
          title: Text(
            s.connectionDetails,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                metaRow('Host', hostLabel),
                metaRow('Network', conn.network.toUpperCase()),
                if (conn.process.isNotEmpty) metaRow('Process', conn.process),
                if (conn.rule.isNotEmpty) metaRow('Rule', conn.rule),
                metaRow('Chain', routeLabel),
                metaRow(
                  'Traffic',
                  '↓${_formatBytes(conn.download)}  ↑${_formatBytes(conn.upload)}',
                ),
                if (widget.onAddQuickRule != null && conn.host.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () {
                          final rule =
                              MonitorAggregator.buildQuickRuleForConnection(
                                host: conn.host,
                                target: 'DIRECT',
                              );
                          Navigator.pop(ctx);
                          _addQuickRule(rule);
                        },
                        icon: const Icon(Icons.alt_route_rounded, size: 16),
                        label: Text(s.quickRuleBypass),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          final rule =
                              MonitorAggregator.buildQuickRuleForConnection(
                                host: conn.host,
                                target: 'PROXY',
                              );
                          Navigator.pop(ctx);
                          _addQuickRule(rule);
                        },
                        icon: const Icon(Icons.shield_outlined, size: 16),
                        label: Text(s.quickRuleProxy),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () {
                          final rule =
                              MonitorAggregator.buildQuickRuleForConnection(
                                host: conn.host,
                                target: 'REJECT',
                              );
                          Navigator.pop(ctx);
                          _addQuickRule(rule);
                        },
                        icon: Icon(
                          Icons.block_rounded,
                          size: 16,
                          color: cs.error,
                        ),
                        label: Text(
                          s.quickRuleBlock,
                          style: TextStyle(color: cs.error),
                        ),
                      ),
                      if (conn.process.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: () {
                            final rule =
                                MonitorAggregator.buildQuickRuleForConnection(
                                  host: conn.host,
                                  processName: conn.process,
                                  target: 'DIRECT',
                                  byProcess: true,
                                );
                            Navigator.pop(ctx);
                            _addQuickRule(rule);
                          },
                          icon: const Icon(Icons.apps_rounded, size: 16),
                          label: Text(s.quickRuleBypassProcess),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: conn.host));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(s.linkCopied)),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 16),
              label: Text(s.copyHost),
            ),
            TextButton(
              onPressed: () {
                widget.coreService.closeConnection(conn.id);
                Navigator.pop(ctx);
              },
              child: Text(s.closeConnection, style: TextStyle(color: cs.error)),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(s.ok),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = widget.strings;
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final query = _searchController.text.trim().toLowerCase();

    final sortedConns = [..._snapshot.connections]
      ..sort((a, b) => (b.download + b.upload).compareTo(a.download + a.upload));
    final filteredConns = sortedConns.where((c) {
      if (query.isEmpty) return true;
      return c.host.toLowerCase().contains(query) ||
          c.process.toLowerCase().contains(query) ||
          c.rule.toLowerCase().contains(query) ||
          c.chains.any((ch) => ch.toLowerCase().contains(query));
    }).toList();

    final processBuckets = MonitorAggregator.aggregateByProcess(filteredConns);
    final breakdownBuckets = processBuckets.isNotEmpty
        ? processBuckets
        : MonitorAggregator.aggregateByHost(filteredConns);
    final breakdownMaxBytes = breakdownBuckets.isEmpty
        ? 1
        : (breakdownBuckets.first.totalBytes > 0
              ? breakdownBuckets.first.totalBytes
              : 1);

    final filteredLogs = _logs.where((l) {
      if (_logLevelFilter != 'all' && l.level != _logLevelFilter) return false;
      if (query.isEmpty) return true;
      return l.message.toLowerCase().contains(query);
    }).toList();

    Widget buildBody() {
      if (!widget.isConnected) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.wifi_off_rounded,
                  size: 44,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  s.monitorOfflineHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ),
        );
      }

      return LayoutBuilder(
        builder: (context, constraints) {
          final maxH = constraints.hasBoundedHeight
              ? constraints.maxHeight
              : MediaQuery.sizeOf(context).height * 0.72;
          return SizedBox(
            height: maxH,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<int>(
                  segments: [
                    ButtonSegment(
                      value: 0,
                      icon: const Icon(Icons.hub_rounded, size: 18),
                      label: Text(
                        '${s.connectionsTab} (${_snapshot.connections.length})',
                      ),
                    ),
                    ButtonSegment(
                      value: 1,
                      icon: const Icon(Icons.article_rounded, size: 18),
                      label: Text('${s.logsTab} (${_logs.length})'),
                    ),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (sel) {
                    if (sel.isNotEmpty) setState(() => _tab = sel.first);
                  },
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: s.splitTunnelSearchHint,
                          prefixIcon: const Icon(Icons.search_rounded),
                          isDense: true,
                          border: const OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filledTonal(
                      tooltip: _paused ? s.resumeStream : s.pauseStream,
                      onPressed: () => setState(() => _paused = !_paused),
                      icon: Icon(
                        _paused
                            ? Icons.play_arrow_rounded
                            : Icons.pause_rounded,
                      ),
                    ),
                    if (_tab == 0) ...[
                      const SizedBox(width: 4),
                      FilledButton.tonalIcon(
                        onPressed: _closeAll,
                        icon: const Icon(Icons.delete_sweep_rounded, size: 18),
                        label: Text(s.closeAllConnections),
                      ),
                    ] else ...[
                      const SizedBox(width: 4),
                      IconButton.filledTonal(
                        tooltip: s.copyLogs,
                        onPressed: filteredLogs.isEmpty
                            ? null
                            : () {
                                final text =
                                    MonitorAggregator.formatLogsForExport(
                                      filteredLogs,
                                    );
                                Clipboard.setData(ClipboardData(text: text));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text(s.logsCopied)),
                                );
                              },
                        icon: const Icon(Icons.copy_rounded, size: 18),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filledTonal(
                        tooltip: s.clear,
                        onPressed: () => setState(() => _logs.clear()),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                if (_tab == 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '↓ ${_formatBytes(_snapshot.downloadTotal)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.primary,
                          ),
                        ),
                        Text(
                          '↑ ${_formatBytes(_snapshot.uploadTotal)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: cs.secondary,
                          ),
                        ),
                        FilterChip(
                          visualDensity: VisualDensity.compact,
                          selected: _showTopBreakdown,
                          onSelected: (v) =>
                              setState(() => _showTopBreakdown = v),
                          avatar: const Icon(Icons.bar_chart_rounded, size: 16),
                          label: Text(
                            processBuckets.isNotEmpty
                                ? s.topAppsLabel
                                : s.topHostsLabel,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final lvl in ['all', 'info', 'warning', 'error'])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: FilterChip(
                                label: Text(lvl.toUpperCase()),
                                selected: _logLevelFilter == lvl,
                                onSelected: (_) =>
                                    setState(() => _logLevelFilter = lvl),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                Expanded(
                  child: _tab == 0
                      ? (filteredConns.isEmpty
                            ? Center(
                                child: Text(
                                  s.noConnectionsYet,
                                  style: TextStyle(color: cs.onSurfaceVariant),
                                ),
                              )
                            : (_showTopBreakdown
                                  ? ListView.separated(
                                      itemCount: breakdownBuckets.length,
                                      separatorBuilder: (_, _) =>
                                          const SizedBox(height: 8),
                                      itemBuilder: (_, index) {
                                        final b = breakdownBuckets[index];
                                        final ratio =
                                            (b.totalBytes / breakdownMaxBytes)
                                                .clamp(0.0, 1.0);
                                        return Container(
                                          padding: const EdgeInsets.all(10),
                                          decoration: BoxDecoration(
                                            color: cs.surfaceContainerLow,
                                            borderRadius: MdShape.mediumRadius,
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Text(
                                                      b.label,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w600,
                                                        fontSize: 13,
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    '${b.connectionCount} · ↓${_formatBytes(b.download)} ↑${_formatBytes(b.upload)}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontFamily:
                                                          widget.monoFontFamily,
                                                      color:
                                                          cs.onSurfaceVariant,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 6),
                                              ClipRRect(
                                                borderRadius:
                                                    MdShape.fullRadius,
                                                child: LinearProgressIndicator(
                                                  value: ratio,
                                                  minHeight: 6,
                                                  backgroundColor:
                                                      cs.surfaceContainerHighest,
                                                ),
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    )
                                  : ListView.separated(
                                      itemCount: filteredConns.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(height: 1),
                                      itemBuilder: (_, index) {
                                        final c = filteredConns[index];
                                        final routeLabel = c.chains.isNotEmpty
                                            ? c.chains.reversed.join(' → ')
                                            : 'DIRECT';
                                        final primaryRoute = c.chains.isNotEmpty
                                            ? c.chains.last
                                            : 'DIRECT';
                                        return ListTile(
                                          dense: true,
                                          contentPadding: EdgeInsets.zero,
                                          onTap: () =>
                                              _showConnectionDetails(c),
                                          title: Text(
                                            c.port.isNotEmpty
                                                ? '${c.host}:${c.port}'
                                                : c.host,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w600,
                                              fontSize: 13,
                                            ),
                                          ),
                                          subtitle: Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: _routeBg(
                                                    primaryRoute,
                                                    cs,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  routeLabel,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w600,
                                                    color: _routeFg(
                                                      primaryRoute,
                                                      cs,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              if (c.process.isNotEmpty)
                                                Text(
                                                  c.process,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                                ),
                                              Text(
                                                '↓${_formatBytes(c.download)} ↑${_formatBytes(c.upload)}',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: cs.onSurfaceVariant,
                                                ),
                                              ),
                                            ],
                                          ),
                                          trailing: IconButton(
                                            icon: const Icon(
                                              Icons.close_rounded,
                                              size: 18,
                                            ),
                                            onPressed: () => widget.coreService
                                                .closeConnection(c.id),
                                          ),
                                        );
                                      },
                                    )))
                      : (filteredLogs.isEmpty
                            ? Center(
                                child: Text(
                                  s.noLogsYet,
                                  style: TextStyle(color: cs.onSurfaceVariant),
                                ),
                              )
                            : ListView.builder(
                                itemCount: filteredLogs.length,
                                itemBuilder: (_, index) {
                                  final log = filteredLogs[index];
                                  final badgeColor = log.level == 'error'
                                      ? cs.error
                                      : (log.level == 'warning'
                                            ? cs.tertiary
                                            : cs.primary);
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 3,
                                    ),
                                    child: SelectableText.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text:
                                                '[${log.level.toUpperCase()}] ',
                                            style: TextStyle(
                                              color: badgeColor,
                                              fontWeight: FontWeight.w700,
                                              fontFamily: widget.monoFontFamily,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                          TextSpan(
                                            text: log.message,
                                            style: TextStyle(
                                              color: cs.onSurface,
                                              fontFamily: widget.monoFontFamily,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              )),
                ),
              ],
            ),
          );
        },
      );
    }

    if (isCompact) {
      return Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              s.liveMonitor,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: buildBody(),
          ),
        ),
      );
    }

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      title: Text(
        s.liveMonitor,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SizedBox(
          width: double.maxFinite,
          height: 520,
          child: buildBody(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.ok),
        ),
      ],
    );
  }
}
