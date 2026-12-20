import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core_service.dart';
import '../localization.dart';
import '../services/diagnostics_service.dart';
import '../theme/m3_tokens.dart';

class DiagnosticsDialog extends StatefulWidget {
  final CoreService coreService;
  final AxisStrings strings;
  final bool isConnected;
  final String? monoFontFamily;

  const DiagnosticsDialog({
    super.key,
    required this.coreService,
    required this.strings,
    required this.isConnected,
    this.monoFontFamily,
  });

  @override
  State<DiagnosticsDialog> createState() => _DiagnosticsDialogState();
}

class _DiagnosticsDialogState extends State<DiagnosticsDialog> {
  int _tab = 0;
  bool _isRunning = false;
  bool _isReloading = false;
  bool _isLoadingYaml = false;
  List<ConnectivityProbeResult> _results = const [];
  String _configYaml = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadConfigYaml();
    _runDiagnostics();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _runDiagnostics() async {
    if (_isRunning) return;
    setState(() => _isRunning = true);
    try {
      final results = await DiagnosticsService.runAll(
        useLocalProxy: widget.isConnected,
        proxyPort: widget.coreService.effectiveMixedPort,
      );
      if (!mounted) return;
      setState(() => _results = results);
    } finally {
      if (mounted) setState(() => _isRunning = false);
    }
  }

  Future<void> _loadConfigYaml() async {
    setState(() => _isLoadingYaml = true);
    try {
      final yaml = await DiagnosticsService.readGeneratedConfigYaml();
      if (!mounted) return;
      setState(() => _configYaml = yaml);
    } finally {
      if (mounted) setState(() => _isLoadingYaml = false);
    }
  }

  Future<void> _flushDns() async {
    final ok = await widget.coreService.flushFakeIpCache();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? widget.strings.dnsCacheFlushed
              : widget.strings.dnsCacheFlushFailed,
        ),
      ),
    );
  }

  Future<void> _reloadConfig() async {
    if (_isReloading) return;
    setState(() => _isReloading = true);
    try {
      final ok = await widget.coreService.reloadCoreConfig();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ok
                ? widget.strings.coreConfigReloaded
                : widget.strings.coreConfigReloadFailed,
          ),
        ),
      );
      if (ok) {
        await _loadConfigYaml();
      }
    } finally {
      if (mounted) setState(() => _isReloading = false);
    }
  }

  Color _latencyColor(int ms, ColorScheme cs) {
    if (ms < 300) return Colors.green;
    if (ms < 900) return Colors.orange;
    return cs.error;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final s = widget.strings;
    final isCompact = MediaQuery.sizeOf(context).width < 600;

    final okResults = _results.where((r) => r.ok).toList();
    final latencyList = okResults
        .map((r) => r.latencyMs)
        .whereType<int>()
        .toList();
    final avgMs = latencyList.isEmpty
        ? null
        : (latencyList.reduce((a, b) => a + b) / latencyList.length).round();

    final filteredLines = DiagnosticsService.filterConfigLines(
      _configYaml,
      _searchController.text,
    );

    Widget buildConnectivityTab() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                onPressed: _isRunning ? null : _runDiagnostics,
                icon: _isRunning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 18),
                label: Text(s.diagnosticsRunCheck),
              ),
              if (widget.isConnected) ...[
                OutlinedButton.icon(
                  onPressed: _flushDns,
                  icon: const Icon(Icons.cleaning_services_rounded, size: 16),
                  label: Text(s.flushDnsCache),
                ),
                OutlinedButton.icon(
                  onPressed: _isReloading ? null : _reloadConfig,
                  icon: _isReloading
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.restart_alt_rounded, size: 16),
                  label: Text(s.reloadCoreConfig),
                ),
              ],
              OutlinedButton.icon(
                onPressed: () {
                  final settings = widget.coreService.settings;
                  final report = DiagnosticsService.buildReport(
                    platform: Platform.operatingSystem,
                    isConnected: widget.isConnected,
                    proxyMode: widget.coreService.currentMode,
                    routingMode: settings.routingMode,
                    mixedPort: widget.coreService.effectiveMixedPort,
                    allowLan: settings.allowLan,
                    ipv6: settings.ipv6,
                    customDnsEnabled: settings.customDnsEnabled,
                    splitTunnelMode: settings.splitTunnelMode,
                    splitTunnelCount: settings.splitTunnelItems.length,
                    probeResults: _results,
                  );
                  Clipboard.setData(ClipboardData(text: report));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(s.reportCopied)),
                  );
                },
                icon: const Icon(Icons.summarize_outlined, size: 16),
                label: Text(s.copyDiagnosticReport),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: MdShape.mediumRadius,
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: widget.isConnected
                        ? cs.primaryContainer
                        : cs.surfaceContainerHigh,
                    borderRadius: MdShape.fullRadius,
                  ),
                  child: Text(
                    widget.isConnected
                        ? s.diagnosticsViaProxy
                        : s.diagnosticsDirect,
                    style: textTheme.labelSmall?.copyWith(
                      color: widget.isConnected
                          ? cs.onPrimaryContainer
                          : cs.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_results.isNotEmpty)
                  Text(
                    avgMs != null
                        ? '${okResults.length}/${_results.length} ${s.diagnosticsReachable} · ${s.diagnosticsAvg} $avgMs ms'
                        : '${okResults.length}/${_results.length} ${s.diagnosticsReachable}',
                    style: textTheme.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _isRunning && _results.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : ListView.separated(
                    itemCount: _results.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final r = _results[index];
                      final color = r.ok
                          ? _latencyColor(r.latencyMs ?? 0, cs)
                          : cs.error;
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        leading: Icon(
                          r.ok
                              ? Icons.check_circle_rounded
                              : Icons.error_outline_rounded,
                          color: r.ok ? Colors.green : cs.error,
                          size: 20,
                        ),
                        title: Text(
                          r.target.label,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          r.ok
                              ? 'HTTP ${r.statusCode ?? '-'} · ${r.target.url}'
                              : '${r.error ?? s.timedOut} · ${r.target.url}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        trailing: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: MdShape.fullRadius,
                          ),
                          child: Text(
                            r.ok && r.latencyMs != null
                                ? '${r.latencyMs} ms'
                                : 'FAIL',
                            style: textTheme.labelSmall?.copyWith(
                              fontFamily: widget.monoFontFamily,
                              color: color,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    }

    Widget buildConfigTab() {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: s.splitTunnelSearchHint,
                    prefixIcon: const Icon(Icons.search_rounded, size: 18),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear_rounded, size: 16),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                          )
                        : null,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: MdShape.smallRadius,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: s.refreshIp,
                onPressed: _isLoadingYaml ? null : _loadConfigYaml,
                icon: const Icon(Icons.refresh_rounded, size: 20),
              ),
              const SizedBox(width: 4),
              IconButton.filledTonal(
                tooltip: s.copyLink,
                onPressed: _configYaml.trim().isEmpty
                    ? null
                    : () {
                        Clipboard.setData(ClipboardData(text: _configYaml));
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.configCopied)),
                        );
                      },
                icon: const Icon(Icons.copy_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.surfaceContainerLow,
                borderRadius: MdShape.mediumRadius,
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
              ),
              child: _isLoadingYaml
                  ? const Center(child: CircularProgressIndicator())
                  : (_configYaml.trim().isEmpty
                        ? Center(
                            child: Text(
                              s.configNotGeneratedYet,
                              style: TextStyle(color: cs.onSurfaceVariant),
                            ),
                          )
                        : SingleChildScrollView(
                            child: SelectableText(
                              filteredLines.join('\n'),
                              style: TextStyle(
                                fontFamily: widget.monoFontFamily,
                                fontSize: 12,
                                height: 1.4,
                              ),
                            ),
                          )),
            ),
          ),
        ],
      );
    }

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<int>(
          segments: [
            ButtonSegment(
              value: 0,
              icon: const Icon(Icons.network_check_rounded, size: 18),
              label: Text(s.diagnosticsConnectivityTab),
            ),
            ButtonSegment(
              value: 1,
              icon: const Icon(Icons.description_outlined, size: 18),
              label: Text(s.diagnosticsConfigTab),
            ),
          ],
          selected: {_tab},
          onSelectionChanged: (sel) {
            if (sel.isNotEmpty) setState(() => _tab = sel.first);
          },
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _tab == 0 ? buildConnectivityTab() : buildConfigTab(),
        ),
      ],
    );

    if (isCompact) {
      return Dialog.fullscreen(
        child: Scaffold(
          backgroundColor: cs.surface,
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.pop(context),
            ),
            title: Text(
              s.diagnosticsTitle,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          body: SafeArea(
            child: Padding(padding: const EdgeInsets.all(16), child: body),
          ),
        ),
      );
    }

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: MdShape.extraLargeRadius),
      title: Text(
        s.diagnosticsTitle,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SizedBox(width: double.maxFinite, height: 520, child: body),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.ok),
        ),
      ],
    );
  }
}
