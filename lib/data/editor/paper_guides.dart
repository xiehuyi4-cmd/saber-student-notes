/// Display guides are independent of text line height and ink geometry.
/// The metric grid has 42 cells across the short side of an A4 sheet.
class PaperGuides {
  const new({
    this.diameter = 1.8,
    this.pitch = 0,
    this.strength = 24,
    this.metric = false,
    this.major = false,
  });

  final double diameter;
  final int pitch, strength;
  final bool metric, major;

  int spacing(int fallback) => pitch == 0 ? fallback.clamp(8, 240) : pitch;
  double cell(double shortSide) => shortSide / 42;

  static PaperGuides parse(Object? raw) {
    if (raw is! Map) return const PaperGuides();
    num read(String key, num fallback) {
      final n = raw[key];
      return n is num && n.isFinite ? n : fallback;
    }
    final space = read('pitch', 0).round();
    return PaperGuides(
      diameter: read('dot', 1.8).clamp(1.0, 4.0).toDouble(),
      pitch: space == 0 ? 0 : space.clamp(16, 80),
      strength: read('tone', 24).round().clamp(8, 50),
      metric: raw['a4'] == true,
      major: raw['major'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
    'dot': diameter, 'pitch': pitch, 'tone': strength,
    'a4': metric, 'major': major,
  };
}
