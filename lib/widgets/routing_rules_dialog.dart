import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../localization.dart';
import '../services/rule_conflict_service.dart';
import '../services/routing_rules_service.dart';
import '../theme/m3_tokens.dart';

class RoutingRulesDialog extends StatefulWidget {
  final String initialRules;
  final AxisStrings strings;
  final String? monoFontFamily;
  final ValueChanged<String> onSave;

  const RoutingRulesDialog({
    super.key,
    required this.initialRules,
    required this.strings,
    required this.onSave,
    this.monoFontFamily,
  });

  @override
  State<RoutingRulesDialog> createState() => _RoutingRulesDialogState();
}

class _RoutingRulesDialogState extends State<RoutingRulesDialog> {
  late final TextEditingController _rulesController;
  final TextEditingController _quickValueController = TextEditingController();
  final TextEditingController _testerController = TextEditingController();

  String _selectedType = 'DOMAIN-SUFFIX';
  String _selectedTarget = 'DIRECT';
  bool _showIssues = false;

  late RoutingRuleValidationResult _validation;
  List<RuleConflict> _conflicts = const [];
  RuleMatchResult? _matchResult;

  @override
  void initState() {
    super.initState();
    _rulesController = TextEditingController(text: widget.initialRules);
    _validation = RoutingRulesService.validate(_rulesController.text);
    _conflicts = RuleConflictService.analyze(_rulesController.text);
  }

  @override
  void dispose() {
    _rulesController.dispose();
    _quickValueController.dispose();
    _testerController.dispose();
    super.dispose();
  }

  void _recompute() {
    setState(() {
      _validation = RoutingRulesService.validate(_rulesController.text);
      _conflicts = RuleConflictService.analyze(_rulesController.text);
      _matchResult = _testerController.text.trim().isEmpty
          ? null
          : RoutingRulesService.testInput(
              _rulesController.text,
              _testerController.text,
            );
      if (_validation.issues.isEmpty && _conflicts.isEmpty) _showIssues = false;
    });
  }

  String _presetLabel(String id) {
    final s = widget.strings;
    return switch (id) {
      'lan_bypass' => s.presetLanBypass,
      'ad_block' => s.presetAdBlock,
      'bypass_ru' => s.presetBypassRu,
      'bypass_cn' => s.presetBypassCn,
      'proxy_ai' => s.presetProxyAi,
      _ => id,
    };
  }

  void _appendQuickRule() {
    final isMatch = _selectedType == 'MATCH';
    final value = _quickValueController.text.trim();
    if (!isMatch && value.isEmpty) return;

    final rule = RoutingRule(
      type: _selectedType,
      value: isMatch ? '' : value,
      target: _selectedTarget,
    ).format();

    final current = _rulesController.text.trimRight();
    final next = current.isEmpty ? rule : '$current\n$rule';
    _rulesController.text = next;
    _rulesController.selection = TextSelection.collapsed(offset: next.length);
    _quickValueController.clear();
    _recompute();
  }

  void _applyPreset(RoutingRulePreset preset) {
    final next = RoutingRulesService.applyPreset(_rulesController.text, preset);
    if (next == _rulesController.text) return;
    _rulesController.text = next;
    _rulesController.selection = TextSelection.collapsed(offset: next.length);
    _recompute();
  }

  void _save() {
    widget.onSave(_rulesController.text);
    Navigator.of(context).pop();
  }

  Color _targetBg(String target, ColorScheme cs) {
    final upper = target.toUpperCase();
    if (upper.contains('REJECT')) return cs.errorContainer;
    if (upper.contains('DIRECT')) return cs.secondaryContainer;
    return cs.primaryContainer;
  }

  Color _targetFg(String target, ColorScheme cs) {
    final upper = target.toUpperCase();
    if (upper.contains('REJECT')) return cs.onErrorContainer;
    if (upper.contains('DIRECT')) return cs.onSecondaryContainer;
    return cs.onPrimaryContainer;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final s = widget.strings;
    final isCompact = MediaQuery.sizeOf(context).width < 600;
    final testQuery = _testerController.text.trim();

    final quickAddSection = Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: MdShape.largeRadius,
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            s.rulesQuickAdd,
            style: textTheme.labelMedium?.copyWith(
              color: cs.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<String>(
                value: _selectedType,
                isDense: true,
                borderRadius: MdShape.mediumRadius,
                underline: const SizedBox.shrink(),
                items: RoutingRulesService.supportedTypes
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(
                          t,
                          style: TextStyle(
                            fontFamily: widget.monoFontFamily,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _selectedType = v);
                },
              ),
              if (_selectedType != 'MATCH')
                SizedBox(
                  width: isCompact ? double.infinity : 200,
                  child: TextField(
                    controller: _quickValueController,
                    onSubmitted: (_) => _appendQuickRule(),
                    decoration: InputDecoration(
                      hintText: s.rulesValueHint,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: MdShape.smallRadius,
                      ),
                    ),
                    style: TextStyle(
                      fontFamily: widget.monoFontFamily,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              DropdownButton<String>(
                value: _selectedTarget,
                isDense: true,
                borderRadius: MdShape.mediumRadius,
                underline: const SizedBox.shrink(),
                items: RoutingRulesService.defaultTargets
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(
                          t,
                          style: TextStyle(
                            fontFamily: widget.monoFontFamily,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _selectedTarget = v);
                },
              ),
              IconButton.filledTonal(
                tooltip: s.add,
                onPressed: _appendQuickRule,
                icon: const Icon(Icons.add_rounded, size: 20),
              ),
            ],
          ),
        ],
      ),
    );

    final presetsSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          s.rulesPresetsLabel,
          style: textTheme.labelMedium?.copyWith(
            color: cs.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: RoutingRulesService.presets.map((preset) {
            final applied = RoutingRulesService.isPresetApplied(
              _rulesController.text,
              preset,
            );
            return FilterChip(
              label: Text(_presetLabel(preset.id)),
              selected: applied,
              onSelected: (_) => _applyPreset(preset),
              visualDensity: VisualDensity.compact,
            );
          }).toList(),
        ),
      ],
    );

    final testerSection = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _testerController,
          onChanged: (_) => _recompute(),
          decoration: InputDecoration(
            hintText: s.rulesTesterHint,
            prefixIcon: const Icon(Icons.travel_explore_rounded, size: 18),
            suffixIcon: testQuery.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear_rounded, size: 16),
                    onPressed: () {
                      _testerController.clear();
                      _recompute();
                    },
                  )
                : null,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(borderRadius: MdShape.smallRadius),
          ),
          style: TextStyle(fontFamily: widget.monoFontFamily, fontSize: 12.5),
        ),
        if (testQuery.isNotEmpty) ...[
          const SizedBox(height: 6),
          if (_matchResult != null)
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _targetBg(_matchResult!.target, cs),
                    borderRadius: MdShape.fullRadius,
                  ),
                  child: Text(
                    _matchResult!.target,
                    style: textTheme.labelSmall?.copyWith(
                      color: _targetFg(_matchResult!.target, cs),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  '${s.rulesLineLabel} ${_matchResult!.lineNumber}: ${_matchResult!.rule.rawLine}',
                  style: textTheme.bodySmall?.copyWith(
                    fontFamily: widget.monoFontFamily,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            )
          else
            Text(
              s.rulesNoMatch,
              style: textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
        ],
      ],
    );

    final validationStrip = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    _validation.isValid
                        ? Icons.check_circle_outline_rounded
                        : Icons.warning_amber_rounded,
                    size: 16,
                    color: _validation.isValid ? cs.primary : cs.error,
                  ),
                  Text(
                    '${_validation.validRules.length} ${s.rulesValidSummary}',
                    style: textTheme.labelMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (!_validation.isValid)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${_validation.issues.length} ${s.rulesIssuesSummary}',
                        style: TextStyle(color: cs.onErrorContainer),
                      ),
                      backgroundColor: cs.errorContainer,
                      side: BorderSide.none,
                      onPressed: () =>
                          setState(() => _showIssues = !_showIssues),
                    ),
                  if (_conflicts.isNotEmpty)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${_conflicts.length} ${s.rulesConflictsLabel}',
                        style: TextStyle(color: cs.onTertiaryContainer),
                      ),
                      backgroundColor: cs.tertiaryContainer,
                      side: BorderSide.none,
                      onPressed: () =>
                          setState(() => _showIssues = !_showIssues),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: s.wizardPaste,
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: () async {
                final data = await Clipboard.getData(Clipboard.kTextPlain);
                final text = data?.text ?? '';
                if (text.trim().isEmpty) return;
                _rulesController.text = text;
                _rulesController.selection = TextSelection.collapsed(
                  offset: text.length,
                );
                _recompute();
              },
              icon: const Icon(Icons.content_paste_rounded),
            ),
            IconButton(
              tooltip: s.copyLink,
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: _rulesController.text.trim().isEmpty
                  ? null
                  : () {
                      Clipboard.setData(
                        ClipboardData(text: _rulesController.text),
                      );
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(s.linkCopied)),
                      );
                    },
              icon: const Icon(Icons.copy_rounded),
            ),
            IconButton(
              tooltip: s.clear,
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: _rulesController.text.isEmpty
                  ? null
                  : () {
                      _rulesController.clear();
                      _recompute();
                    },
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ),
        if (_showIssues &&
            (_validation.issues.isNotEmpty || _conflicts.isNotEmpty)) ...[
          const SizedBox(height: 6),
          Container(
            constraints: const BoxConstraints(maxHeight: 112),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: cs.errorContainer.withValues(alpha: 0.45),
              borderRadius: MdShape.smallRadius,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                ..._validation.issues.map(
                  (issue) => Text(
                    '${s.rulesLineLabel} ${issue.lineNumber}: ${issue.reason}',
                    style: textTheme.bodySmall?.copyWith(
                      color: cs.onErrorContainer,
                      fontFamily: widget.monoFontFamily,
                    ),
                  ),
                ),
                ..._conflicts.map(
                  (c) => Text(
                    '${s.rulesLineLabel} ${c.lineNumber}: ${c.kind == RuleConflictKind.duplicate ? s.ruleDuplicateHint : s.ruleShadowedHint}',
                    style: textTheme.bodySmall?.copyWith(
                      color: cs.onTertiaryContainer,
                      fontFamily: widget.monoFontFamily,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );

    final rulesField = TextField(
      controller: _rulesController,
      onChanged: (_) => _recompute(),
      maxLines: null,
      expands: true,
      keyboardType: TextInputType.multiline,
      textAlignVertical: TextAlignVertical.top,
      decoration: InputDecoration(
        hintText:
            '# Example:\n# DOMAIN-SUFFIX,google.com,DIRECT\n# DOMAIN-KEYWORD,github,PROXY\n# IP-CIDR,192.168.0.0/16,DIRECT,no-resolve',
        border: OutlineInputBorder(borderRadius: MdShape.largeRadius),
        filled: true,
      ),
      style: TextStyle(fontFamily: widget.monoFontFamily, fontSize: 13),
    );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        quickAddSection,
        const SizedBox(height: 10),
        presetsSection,
        const SizedBox(height: 10),
        testerSection,
        const SizedBox(height: 10),
        Expanded(child: rulesField),
        const SizedBox(height: 8),
        validationStrip,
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
              s.routingRules,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: _save,
                  child: Text(s.saveRules),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: body,
            ),
          ),
        ),
      );
    }

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: MdShape.extraLargeRadius),
      title: Text(
        s.routingRules,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: SizedBox(
          width: double.maxFinite,
          height: 540,
          child: body,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            s.cancel,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(
            s.saveRules,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}
