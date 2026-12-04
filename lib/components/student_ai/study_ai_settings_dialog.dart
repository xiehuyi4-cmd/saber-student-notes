import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_ai/study_ai_config.dart';

/// Dialog for configuring an optional user-owned (BYOK) OpenAI-compatible AI API.
class StudyAiSettingsDialog extends StatefulWidget {
  const StudyAiSettingsDialog({super.key, required this.initialConfig});

  final StudyAiConfig initialConfig;

  @override
  State<StudyAiSettingsDialog> createState() => _StudyAiSettingsDialogState();
}

class _StudyAiSettingsDialogState extends State<StudyAiSettingsDialog> {
  late final TextEditingController baseUrlController = TextEditingController(
    text: widget.initialConfig.baseUrl,
  );
  late final TextEditingController apiKeyController = TextEditingController(
    text: widget.initialConfig.apiKey,
  );
  late final TextEditingController modelController = TextEditingController(
    text: widget.initialConfig.model,
  );
  late var supportsVision = widget.initialConfig.supportsVision;
  var obscureKey = true;
  String? error;

  void applyPreset(StudyAiPreset preset) {
    setState(() {
      baseUrlController.text = preset.baseUrl;
      modelController.text = preset.model;
      supportsVision = preset.supportsVision;
      error = null;
    });
  }

  void save() {
    final config = StudyAiConfig(
      baseUrl: baseUrlController.text.trim(),
      apiKey: apiKeyController.text.trim(),
      model: modelController.text.trim(),
      supportsVision: supportsVision,
    );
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

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('配置 AI 接口（可选 · 自带 API Key）'),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '不配置也可完整使用离线错题本与知识点摘录。配置后，仅在你主动点击“AI 解析”或“AI 总结”时，才会把当前选区图片/文字发送到你填写的接口。API Key 仅保存在本机安全存储中。',
            ),
            const SizedBox(height: 12),
            const Text('快速填入常用服务商：'),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final preset in studyAiPresets)
                  ActionChip(
                    label: Text(preset.name),
                    tooltip: preset.note,
                    onPressed: () => applyPreset(preset),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: baseUrlController,
              decoration: const InputDecoration(
                labelText: 'API Base URL',
                hintText: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: apiKeyController,
              obscureText: obscureKey,
              decoration: InputDecoration(
                labelText: 'API Key',
                hintText: 'sk-...',
                suffixIcon: IconButton(
                  icon: Icon(obscureKey ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => obscureKey = !obscureKey),
                ),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: modelController,
              decoration: const InputDecoration(
                labelText: '模型名称',
                hintText: '例如 qwen-vl-max / gemini-2.5-flash / gpt-4o-mini',
              ),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('该模型支持识图（多模态）'),
              subtitle: const Text('开启后可直接识别手写题目、批改标记与公式截图'),
              value: supportsVision,
              onChanged: (v) => setState(() => supportsVision = v),
            ),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context, const StudyAiConfig()),
        child: const Text('清除配置'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FilledButton(
        onPressed: save,
        child: const Text('保存配置'),
      ),
    ],
  );
}
