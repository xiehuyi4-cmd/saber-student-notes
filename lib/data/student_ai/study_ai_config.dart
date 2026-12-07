import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Preset OpenAI-compatible endpoints for optional BYOK AI analysis.
class StudyAiPreset {
  const new({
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
    name: '通义千问 VL',
    baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
    model: 'qwen-vl-max',
    supportsVision: true,
    note: '阿里云百炼（推荐国内），支持手写题目与公式识图',
  ),
  StudyAiPreset(
    name: 'Kimi (Moonshot)',
    baseUrl: 'https://api.moonshot.cn/v1',
    model: 'kimi-k2.6',
    supportsVision: true,
    note: '月之暗面国内直连，支持识图与长文解析',
  ),
  StudyAiPreset(
    name: 'Gemini',
    baseUrl: 'https://generativelanguage.googleapis.com/v1beta/openai',
    model: 'gemini-2.5-flash',
    supportsVision: true,
    note: 'Google AI Studio 兼容接口，多模态与长文总结',
  ),
  StudyAiPreset(
    name: 'OpenAI',
    baseUrl: 'https://api.openai.com/v1',
    model: 'gpt-4o-mini',
    supportsVision: true,
    note: 'OpenAI 官方接口，支持识图与数学推导',
  ),
  StudyAiPreset(
    name: 'DeepSeek',
    baseUrl: 'https://api.deepseek.com/v1',
    model: 'deepseek-chat',
    supportsVision: false,
    note: '高速纯文本整理与总结，暂不支持直接识图',
  ),
];

/// User-owned API configuration (BYOK). Stored locally on device only.
class StudyAiConfig {
  const new({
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
      throw const FormatException('API 地址格式不正确，请以 https:// 开头');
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
    try {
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
    } catch (_) {
      return const StudyAiConfig();
    }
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
