import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Preset OpenAI-compatible endpoints for optional BYOK AI analysis.
class StudyAiPreset {
  const StudyAiPreset({
    required this.name,
    required this.baseUrl,
    required this.model,
    required this.supportsVision,
    required this.note,
  });

  final String name;
  final String baseUrl;
  final String model;
  final bool supportsVision;
  final String note;
}

const studyAiPresets = <StudyAiPreset>[
  StudyAiPreset(
    name: '通义千问 VL (推荐国内)',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    model: 'qwen-vl-max',
    supportsVision: true,
    note: '阿里云百炼 OpenAI 兼容接口，支持手写图片与公式识别',
  ),
  StudyAiPreset(
    name: 'Gemini (多模态)',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    model: 'gemini-2.5-flash',
    supportsVision: true,
    note: 'Google AI Studio OpenAI 兼容接口，支持图片与长文总结',
  ),
  StudyAiPreset(
    name: 'OpenAI (GPT-4o)',
    baseUrl: 'https://api.openai.com/v1',
    model: 'gpt-4o-mini',
    supportsVision: true,
    note: 'OpenAI 官方接口，支持图片与数学解析',
  ),
  StudyAiPreset(
    name: 'DeepSeek (纯文本)',
    baseUrl: 'https://api.deepseek.com/v1',
    model: 'deepseek-chat',
    supportsVision: false,
    note: '仅支持文字整理与总结，不支持直接识图',
  ),
];

/// User-owned API configuration (BYOK). Stored locally on device only.
class StudyAiConfig {
  const StudyAiConfig({
    this.baseUrl = '',
    this.apiKey = '',
    this.model = '',
    this.supportsVision = true,
  });

  final String baseUrl;
  final String apiKey;
  final String model;
  final bool supportsVision;

  bool get isConfigured =>
      baseUrl.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty &&
      model.trim().isNotEmpty;

  /// Resolves `<baseUrl>/chat/completions` and validates http/https scheme.
  Uri get endpointUri {
    final cleaned = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final full = cleaned.endsWith('/chat/completions')
        ? cleaned
        : '$cleaned/chat/completions';
    final uri = Uri.tryParse(full);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      throw FormatException('API 地址格式不正确，请以 https:// 开头');
    }
    return uri;
  }

  StudyAiConfig copyWith({
    String? baseUrl,
    String? apiKey,
    String? model,
    bool? supportsVision,
  }) => StudyAiConfig(
    baseUrl: baseUrl ?? this.baseUrl,
    apiKey: apiKey ?? this.apiKey,
    model: model ?? this.model,
    supportsVision: supportsVision ?? this.supportsVision,
  );
}

class StudyAiConfigStore {
  static const _storage = FlutterSecureStorage();
  static const _kBaseUrl = 'student_ai_base_url';
  static const _kApiKey = 'student_ai_api_key';
  static const _kModel = 'student_ai_model';
  static const _kVision = 'student_ai_supports_vision';

  static Future<StudyAiConfig> load() async {
    final baseUrl = await _storage.read(key: _kBaseUrl) ?? '';
    final apiKey = await _storage.read(key: _kApiKey) ?? '';
    final model = await _storage.read(key: _kModel) ?? '';
    final vision = await _storage.read(key: _kVision);
    return StudyAiConfig(
      baseUrl: baseUrl,
      apiKey: apiKey,
      model: model,
      supportsVision: vision != 'false',
    );
  }

  static Future<void> save(StudyAiConfig config) async {
    await _storage.write(key: _kBaseUrl, value: config.baseUrl.trim());
    await _storage.write(key: _kApiKey, value: config.apiKey.trim());
    await _storage.write(key: _kModel, value: config.model.trim());
    await _storage.write(
      key: _kVision,
      value: config.supportsVision ? 'true' : 'false',
    );
  }

  static Future<void> clear() async {
    await _storage.delete(key: _kBaseUrl);
    await _storage.delete(key: _kApiKey);
    await _storage.delete(key: _kModel);
    await _storage.delete(key: _kVision);
  }
}
