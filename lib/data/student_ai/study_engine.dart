import 'dart:typed_data';

import 'package:llamadart/llamadart.dart';

/// Single local engine for text GGUF and optional image-capable GGUF.
class StudyEngine {
  final _engine = LlamaEngine(LlamaBackend());
  var hasVision = false;

  Future<void> loadModel({required String modelPath, String? projectorPath}) async {
    hasVision = false;
    await LlamaLogging.configure(level: LlamaLogLevel.none);
    await _engine.setModel(
      LlamaModel(
        ModelSource.path(modelPath),
        projector: projectorPath == null ? null : ModelSource.path(projectorPath),
      ),
      params: const ModelParams(
        contextSize: 4096, gpuLayers: 0, device: ComputeDevice.cpu,
        numberOfThreads: 4, numberOfThreadsBatch: 4,
      ),
    );
    hasVision = projectorPath != null;
  }

  /// A new session for each request prevents old questions influencing later ones.
  Stream<String> generate({required String prompt, required int maxTokens, Uint8List? image}) async* {
    if (image != null && !hasVision) throw StateError('请先加载图文模型');
    final session = ChatSession(_engine);
    await for (final chunk in session.create(
      [if (image != null) LlamaImageContent(bytes: image), LlamaTextContent(prompt)],
      params: GenerationParams(maxTokens: maxTokens, temp: 0.2),
      enableThinking: false,
    )) {
      if (chunk.text.isNotEmpty) yield chunk.text;
    }
  }

  Future<void> stop() async => _engine.cancelGeneration();
  Future<void> dispose() => _engine.dispose();
}
