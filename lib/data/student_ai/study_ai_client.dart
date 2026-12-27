import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:saber/data/student_ai/study_ai_config.dart';
import 'package:saber/data/student_ai/study_prompts.dart';

class StudyAiPingResult {
  const new({required this.ok, required this.message});

  final bool ok;
  final String message;
}

/// OpenAI-compatible multimodal/text chat client for user-configured BYOK APIs.
/// No request is ever sent unless the user explicitly configures an API key
/// and triggers an AI action.
class StudyAiClient {
  new({http.Client? httpClient})
    : _externalClient = httpClient;

  final http.Client? _externalClient;
  http.Client? _activeClient;
  var _cancelled = false;

  void cancel() {
    _cancelled = true;
    if (_externalClient == null) {
      _activeClient?.close();
      _activeClient = null;
    }
  }

  void dispose() => cancel();

  /// Builds the user prompt for either multimodal image analysis or text-only.
  static String buildPrompt({
    required StudyTask task,
    required String text,
    required bool hasImages,
  }) {
    final trimmed = text.trim();
    if (!hasImages) {
      return makeStudyPrompt(task, trimmed);
    }
    if (task == StudyTask.handwritingRecognize) {
      final extra = trimmed.isEmpty ? '' : '\n补充提示：$trimmed';
      return '你是专业手写文字与数学公式识别引擎（MyScript/Nebo 风格）。请忠实转录图片中的手写中英文与数学/物理/电路公式：\n'
          '1. 只输出转录后的正文与公式，不要开场白、不要解释、不要替用户解题；\n'
          r'2. 行内公式用 $...$，独立公式用 $$...$$，严格使用标准 LaTeX（保留上下标、分数、积分、矢量 \vec{}、希腊字母、矩阵等）；'
          '\n'
          r'3. 中文文字必须写在公式外面，不要把中文放进 $...$ 内，不要用代码块包裹公式；'
          '\n'
          '4. 无法辨认的字或符号标为 [?]。$extra';
    }
    final instructions = switch (task) {
      StudyTask.checkDerivation => checkDerivationInstructions,
      StudyTask.mistakeReview =>
        '请仔细查看图片中的题目、手写过程和批改/叉号标记，用简体中文整理错题：'
            '1. 题目原文（看不清的字标为[待核对]）；'
            '2. 已知条件与考察知识点；'
            '3. 错误原因分析（如果图中未明确标出错处，标明[需自查错因]）；'
            '4. 完整规范的正确解题步骤；'
            '5. 易错提醒与复练建议。',
      StudyTask.knowledgeSummary =>
        '请仔细查看图片中的笔记、题目和公式，用简体中文总结知识点：'
            '1. 核心概念与定义；'
            '2. 关键公式及符号含义；'
            '3. 适用条件与解题套路；'
            '4. 常见易错点。看不清的地方标为[待核对]，不要编造内容。',
      StudyTask.handwritingRecognize =>
        '请像专业手写数学与笔记识别引擎（MyScript/Nebo）一样，忠实转录图片中的手写中文、英文和数学/物理/电路公式：'
            '1. 只输出转录后的最终正文与公式，不要寒暄、不要解释、不要替用户解题；'
            '2. 行内公式用 \$...\$，独立公式用 \$\$...\$\$，严格使用标准 LaTeX（保留上下标、分数、积分、矢量 \\vec{}、希腊字母与矩阵等）；'
            '3. 中文文字请写在公式外面，不要把中文放进 \$...\$ 内部，也不要用代码块包裹；'
            '4. 实在辨认不清的局部标为 [?]。',
      StudyTask.englishSentenceAnalysis =>
        '请仔细查看图片中的英文段落或长难句，按英语专业精读标准输出简体中文解析：'
            '1. 句子主干划分（明确标出 S / V / O 或主系表）；'
            '2. 从句结构、倒装/省略/非谓语与修饰指向；'
            '3. 核心生词、熟词僻义与固定搭配（请严格用 `- **term** (/phonetic/) (pos): 中文释义` 格式逐行列出，便于收入生词本）；'
            '4. 信达雅中文译文。看不清的单词标为[待核对]，不要编造内容。',
      StudyTask.englishTranslationPolish =>
        '请仔细查看图片中的英语精读文本或英汉/汉英翻译练习，按英语专业翻译标准输出批注：'
            '1. 地道参考译文（如为翻译作业，先点评原文译法再给出高分改写）；'
            '2. 词汇精准度、语域风格、句式衔接与修辞亮点分析；'
            '3. 值得背诵的核心词块与表达（严格用 `- **term** (/phonetic/) (pos): 中文释义与用法` 格式逐行列出）。'
            '看不清的地方标为[待核对]，不要编造内容。',
    };
    final extra = trimmed.isEmpty ? '' : '\n\n【补充文字说明】\n$trimmed';
    return '你是大学生学习助手。仅依据用户提供的图片与文字资料回答。\n'
        '$instructions\n'
        r'数学公式请用 $...$（行内）或 $$...$$（独立）包围；公式内部仅使用标准 LaTeX 符号与英文/数字变量，中文说明文字请写在公式外面，不要把中文放进 $...$ 内，也不要用代码块包裹公式。'
        '$extra';
  }

  /// Sends a minimal non-streaming ping to verify endpoint, API key, and model
  /// reachability without modifying saved configuration.
  Future<StudyAiPingResult> testConnection(StudyAiConfig config) async {
    if (!config.isConfigured) {
      return const StudyAiPingResult(
        ok: false,
        message: '请完整填写 API 地址、API Key 和模型名称。',
      );
    }
    final uri = config.endpointUri;
    final sw = Stopwatch()..start();
    final client = _externalClient ?? http.Client();
    _activeClient = client;
    try {
      final response = await client
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer ${config.apiKey.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': config.model.trim(),
              'max_tokens': 8,
              'messages': const [
                {'role': 'user', 'content': 'ping'},
              ],
            }),
          )
          .timeout(const Duration(seconds: 20));
      sw.stop();
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return StudyAiPingResult(
          ok: true,
          message:
              '连接成功（${sw.elapsedMilliseconds} ms · ${config.model.trim()}）',
        );
      }
      return StudyAiPingResult(
        ok: false,
        message: _formatHttpError(
          response.statusCode,
          utf8.decode(response.bodyBytes, allowMalformed: true),
        ),
      );
    } on TimeoutException {
      return const StudyAiPingResult(
        ok: false,
        message: '连接超时（20 秒未响应），请检查网络或 API Base URL。',
      );
    } catch (e) {
      return StudyAiPingResult(ok: false, message: '连接失败：$e');
    } finally {
      if (_externalClient == null) {
        client.close();
      }
      _activeClient = null;
    }
  }

  /// Sends a streaming OpenAI-compatible `/chat/completions` request.
  Stream<String> generate({
    required StudyAiConfig config,
    required StudyTask task,
    String text = '',
    List<Uint8List> images = const [],
  }) async* {
    if (!config.isConfigured) {
      throw StateError('请先点击“配置 AI 接口”填写 API 地址、Key 和模型名称');
    }
    final nonEmptyImages = images.where((e) => e.isNotEmpty).toList();
    if (nonEmptyImages.isNotEmpty && !config.supportsVision && text.trim().isEmpty) {
      throw StateError(
        '当前配置的模型未开启识图，请在“配置 AI 接口”中开启“支持识图”并选择多模态模型（如通义千问 VL / GPT-4o / Gemini），或先输入文字。',
      );
    }
    final sendImages = config.supportsVision ? nonEmptyImages : const <Uint8List>[];
    final prompt = buildPrompt(
      task: task,
      text: text,
      hasImages: sendImages.isNotEmpty,
    );

    final dynamic userContent = sendImages.isEmpty
        ? prompt
        : <Map<String, dynamic>>[
            {'type': 'text', 'text': prompt},
            for (final bytes in sendImages)
              {
                'type': 'image_url',
                'image_url': {
                  'url': 'data:image/png;base64,${base64Encode(bytes)}',
                },
              },
          ];

    final uri = config.endpointUri;
    final body = jsonEncode({
      'model': config.model.trim(),
      'stream': true,
      'temperature': 0.2,
      'messages': [
        {'role': 'user', 'content': userContent},
      ],
    });

    _cancelled = false;
    final client = _externalClient ?? http.Client();
    _activeClient = client;
    try {
      final request = http.Request('POST', uri)
        ..headers['Authorization'] = 'Bearer ${config.apiKey.trim()}'
        ..headers['Content-Type'] = 'application/json'
        ..headers['Accept'] = 'text/event-stream, application/json'
        ..body = body;

      final response = await client.send(request).timeout(const Duration(seconds: 60));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final errorBytes = await response.stream.toBytes();
        final errorBody = utf8.decode(errorBytes, allowMalformed: true);
        throw StateError(_formatHttpError(response.statusCode, errorBody));
      }

      final contentType = (response.headers['content-type'] ?? '').toLowerCase();
      if (contentType.contains('application/json')) {
        final rawBytes = await response.stream.toBytes();
        final raw = utf8.decode(rawBytes, allowMalformed: true);
        final parsed = _extractNonStreamText(raw);
        if (parsed.isNotEmpty) yield parsed;
        return;
      }

      final lines = response.stream
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());
      await for (final line in lines.timeout(const Duration(seconds: 90))) {
        if (_cancelled) break;
        final trimmed = line.trim();
        if (trimmed.isEmpty || !trimmed.startsWith('data:')) continue;
        final payload = trimmed.substring(5).trim();
        if (payload == '[DONE]') break;
        final chunk = _extractDeltaText(payload);
        if (chunk.isNotEmpty) yield chunk;
      }
    } finally {
      if (_externalClient == null) {
        client.close();
      }
      if (identical(_activeClient, client)) {
        _activeClient = null;
      }
    }
  }

  static String _readContentField(dynamic content) {
    if (content is String) return content;
    if (content is List) {
      final buf = StringBuffer();
      for (final item in content) {
        if (item is Map<String, dynamic> && item['text'] is String) {
          buf.write(item['text'] as String);
        }
      }
      return buf.toString();
    }
    return '';
  }

  static String _extractDeltaText(String jsonLine) {
    try {
      final decoded = jsonDecode(jsonLine);
      if (decoded is! Map<String, dynamic>) return '';
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return '';
      final first = choices.first;
      if (first is! Map<String, dynamic>) return '';
      final delta = first['delta'];
      if (delta is Map<String, dynamic>) {
        final text = _readContentField(delta['content']);
        if (text.isNotEmpty) return text;
      }
      final message = first['message'];
      if (message is Map<String, dynamic>) {
        final text = _readContentField(message['content']);
        if (text.isNotEmpty) return text;
      }
    } catch (_) {
      // Ignore malformed keep-alive or partial SSE metadata frames.
    }
    return '';
  }

  static String _extractNonStreamText(String rawJson) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return '';
      final choices = decoded['choices'];
      if (choices is! List || choices.isEmpty) return '';
      final message = (choices.first as Map<String, dynamic>)['message'];
      if (message is Map<String, dynamic>) {
        return _readContentField(message['content']);
      }
    } catch (_) {
      // Fall through to empty string.
    }
    return '';
  }

  static String _formatHttpError(int statusCode, String body) {
    String detail = '';
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        final err = decoded['error'];
        if (err is Map<String, dynamic> && err['message'] is String) {
          detail = '：${err['message']}';
        } else if (decoded['message'] is String) {
          detail = '：${decoded['message']}';
        }
      }
    } catch (_) {
      final snippet = body.trim();
      if (snippet.isNotEmpty) {
        detail = '：${snippet.length > 160 ? snippet.substring(0, 160) : snippet}';
      }
    }
    return switch (statusCode) {
      401 || 403 => 'API Key 无效或无权限（HTTP $statusCode）$detail',
      404 => '接口地址或模型名称不存在（HTTP 404）$detail',
      429 => '请求过于频繁或额度不足（HTTP 429）$detail',
      _ => '接口返回错误（HTTP $statusCode）$detail',
    };
  }
}
