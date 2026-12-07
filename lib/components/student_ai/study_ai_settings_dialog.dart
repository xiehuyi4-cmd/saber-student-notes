import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_ai/study_ai_client.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';

/// Refined minimalist dialog for configuring an optional user-owned (BYOK)
/// OpenAI-compatible AI API, with clean external labels, provider capability
/// badges, and one-tap live connection testing.
class StudyAiSettingsDialog extends StatefulWidget {
  const new({
    super.key,
    required this.initialConfig,
    this.testConnectionOverride,
  });

  final StudyAiConfig initialConfig;

  /// Optional test hook allowing deterministic connection testing in unit tests.
  final Future<StudyAiPingResult> Function(StudyAiConfig config)?
  testConnectionOverride;

  @override
  State<StudyAiSettingsDialog> createState() => _StudyAiSettingsDialogState();
}

class _StudyAiSettingsDialogState extends State<StudyAiSettingsDialog> {
  late final baseUrlController = TextEditingController(
    text: widget.initialConfig.baseUrl,
  );
  late final apiKeyController = TextEditingController(
    text: widget.initialConfig.apiKey,
  );
  late final modelController = TextEditingController(
    text: widget.initialConfig.model,
  );
  late var supportsVision = widget.initialConfig.supportsVision;
  var obscureKey = true;
  var testing = false;
  String? error;
  StudyAiPingResult? pingResult;

  StudyAiConfig _draftConfig() => StudyAiConfig(
    baseUrl: baseUrlController.text.trim(),
    apiKey: apiKeyController.text.trim(),
    model: modelController.text.trim(),
    supportsVision: supportsVision,
  );

  void applyPreset(StudyAiPreset preset) {
    setState(() {
      baseUrlController.text = preset.baseUrl;
      modelController.text = preset.model;
      supportsVision = preset.supportsVision;
      error = null;
      pingResult = null;
    });
  }

  Future<void> _testConnection() async {
    if (testing) return;
    final config = _draftConfig();
    if (!config.isConfigured) {
      setState(() {
        error = '请先完整填写 API 地址、API Key 和模型名称后再测试连接。';
        pingResult = null;
      });
      return;
    }
    try {
      config.endpointUri;
    } catch (e) {
      setState(() {
        error = '$e';
        pingResult = null;
      });
      return;
    }
    setState(() {
      testing = true;
      error = null;
      pingResult = null;
    });
    final client = StudyAiClient();
    try {
      final res = widget.testConnectionOverride != null
          ? await widget.testConnectionOverride!(config)
          : await client.testConnection(config);
      if (!mounted) return;
      setState(() {
        pingResult = res;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        pingResult = StudyAiPingResult(ok: false, message: '连接异常：$e');
      });
    } finally {
      client.dispose();
      if (mounted) {
        setState(() => testing = false);
      }
    }
  }

  void save() {
    final config = _draftConfig();
    if (!config.isConfigured) {
      setState(() => error = '请完整填写 API 地址、API Key 和模型名称；若暂不使用 AI，可点击“清除配置”。');
      return;
    }
    try {
      config.endpointUri;
    } catch (e) {
      setState(() => error = '$e');
      return;
    }
    Navigator.pop(context, config);
  }

  @override
  void dispose() {
    baseUrlController.dispose();
    apiKeyController.dispose();
    modelController.dispose();
    super.dispose();
  }

  bool _isPresetActive(StudyAiPreset preset) {
    final cur = baseUrlController.text.trim().replaceAll(RegExp(r'/+$'), '');
    return cur.isNotEmpty && cur == preset.baseUrl;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;

    return Dialog(
      insetPadding: const .symmetric(horizontal: 20, vertical: 20),
      shape: const RoundedRectangleBorder(
        borderRadius: .all(.circular(20)),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 580,
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Column(
          mainAxisSize: .min,
          children: [
            // Clean header
            Padding(
              padding: const .fromLTRB(22, 18, 14, 14),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: const .all(.circular(11)),
                    ),
                    child: Icon(
                      Icons.tune_rounded,
                      size: 19,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          '配置 AI 接口',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: .w700,
                            color: colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '可选 · 自带 API Key，仅保存在本机安全存储中',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, size: 20),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
            // Scrollable form body
            Flexible(
              child: SingleChildScrollView(
                padding: const .fromLTRB(22, 16, 22, 18),
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const .symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerLow,
                        borderRadius: const .all(.circular(12)),
                        border: Border.all(color: colorScheme.outlineVariant),
                      ),
                      child: Text(
                        '不配置也可完整使用离线错题本与二刷功能；仅在你主动点击“AI 解析”或“AI 总结”时，才会发送当前选区内容。',
                        style: TextStyle(
                          fontSize: 12.5,
                          height: 1.45,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '常用服务商模板',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: .w600,
                        color: colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in studyAiPresets)
                          _PresetCard(
                            preset: preset,
                            selected: _isPresetActive(preset),
                            onTap: () => applyPreset(preset),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _FieldBlock(
                      label: 'API Base URL',
                      child: TextField(
                        controller: baseUrlController,
                        onChanged: (_) => setState(() {
                          error = null;
                          pingResult = null;
                        }),
                        style: const TextStyle(fontSize: 13.5),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText:
                              'https://dashscope.aliyuncs.com/compatible-mode/v1',
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _FieldBlock(
                      label: 'API Key',
                      child: TextField(
                        controller: apiKeyController,
                        obscureText: obscureKey,
                        onChanged: (_) => setState(() {
                          error = null;
                          pingResult = null;
                        }),
                        style: const TextStyle(fontSize: 13.5),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'sk-...',
                          suffixIcon: IconButton(
                            tooltip: obscureKey ? '显示 Key' : '隐藏 Key',
                            icon: Icon(
                              obscureKey
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 19,
                            ),
                            onPressed: () =>
                                setState(() => obscureKey = !obscureKey),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    _FieldBlock(
                      label: '模型名称',
                      child: TextField(
                        controller: modelController,
                        onChanged: (_) => setState(() {
                          error = null;
                          pingResult = null;
                        }),
                        style: const TextStyle(fontSize: 13.5),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText:
                              '例如 qwen-vl-max / kimi-k2.6 / gemini-2.5-flash / deepseek-chat',
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Material(
                      color: colorScheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: const .all(.circular(12)),
                        side: BorderSide(color: colorScheme.outlineVariant),
                      ),
                      clipBehavior: .antiAlias,
                      child: SwitchListTile(
                        contentPadding: const .symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        dense: true,
                        title: const Text(
                          '该模型支持识图（多模态）',
                          style: TextStyle(fontSize: 13.5, fontWeight: .w600),
                        ),
                        subtitle: Text(
                          '开启后可直接识别手写题目、批改标记与公式截图',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                        value: supportsVision,
                        onChanged: (v) => setState(() => supportsVision = v),
                      ),
                    ),
                    if (pingResult != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const .symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: pingResult!.ok
                              ? const Color(
                                  0xFF16A34A,
                                ).withValues(alpha: isDark ? 0.18 : 0.1)
                              : colorScheme.errorContainer.withValues(
                                  alpha: 0.55,
                                ),
                          borderRadius: const .all(.circular(11)),
                          border: Border.all(
                            color: pingResult!.ok
                                ? const Color(0xFF16A34A).withValues(alpha: 0.5)
                                : colorScheme.error.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              pingResult!.ok
                                  ? Icons.check_circle_outline
                                  : Icons.error_outline,
                              size: 17,
                              color: pingResult!.ok
                                  ? const Color(0xFF15803D)
                                  : colorScheme.error,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                pingResult!.message,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: pingResult!.ok
                                      ? (isDark
                                            ? const Color(0xFF86EFAC)
                                            : const Color(0xFF166534))
                                      : colorScheme.error,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        error!,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Divider(height: 1, color: colorScheme.outlineVariant),
            // Balanced footer action row
            Padding(
              padding: const .fromLTRB(16, 12, 18, 14),
              child: Row(
                children: [
                  TextButton(
                    onPressed: testing
                        ? null
                        : () => Navigator.pop(context, const StudyAiConfig()),
                    style: TextButton.styleFrom(
                      foregroundColor: colorScheme.onSurfaceVariant,
                    ),
                    child: const Text('清除配置'),
                  ),
                  const SizedBox(width: 4),
                  OutlinedButton.icon(
                    key: const ValueKey('study-ai-test-connection'),
                    onPressed: testing ? null : _testConnection,
                    icon: testing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.bolt_rounded, size: 16),
                    label: Text(testing ? '测试中…' : '测试连接'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: testing ? null : save,
                    child: const Text('保存配置'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldBlock extends StatelessWidget {
  const new({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    return Column(
      crossAxisAlignment: .start,
      children: [
        Padding(
          padding: const .only(left: 2, bottom: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: .w600,
              color: colorScheme.onSurface,
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _PresetCard extends StatelessWidget {
  const new({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final StudyAiPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = ColorScheme.of(context);
    final isDark = Theme.brightnessOf(context) == .dark;
    return Tooltip(
      message: preset.note,
      child: InkWell(
        borderRadius: const .all(.circular(11)),
        onTap: onTap,
        child: Container(
          padding: const .symmetric(horizontal: 11, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerLow,
            borderRadius: const .all(.circular(11)),
            border: Border.all(
              color: selected ? colorScheme.primary : colorScheme.outlineVariant,
              width: selected ? 1.3 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: .min,
            children: [
              Text(
                preset.name,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: selected ? .w600 : .w500,
                  color: selected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurface,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const .symmetric(horizontal: 5, vertical: 1.5),
                decoration: BoxDecoration(
                  color: preset.supportsVision
                      ? colorScheme.primary.withValues(alpha: isDark ? 0.25 : 0.12)
                      : colorScheme.surfaceContainerHighest,
                  borderRadius: const .all(.circular(5)),
                ),
                child: Text(
                  preset.supportsVision ? '识图' : '文本',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: .w600,
                    color: preset.supportsVision
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
