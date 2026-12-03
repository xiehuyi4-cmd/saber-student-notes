/// Detect common decoding failures; this does not assess mathematical accuracy.
bool hasObviousRecognitionCorruption(String text) =>
    text.contains('\uFFFD') || text.contains('▽') || text.contains('▼') ||
    RegExp(r'\?{3}|[\x00-\x08\x0b\x0c\x0e-\x1f]').hasMatch(text);
