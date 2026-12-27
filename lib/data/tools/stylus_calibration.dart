/// A robust working range measured with the user's own pen. Never infer a
/// hardware pressure resolution from the device name or a constant sample.
class const StylusCalibration(final double light, final double firm) {
  static StylusCalibration? measure(Iterable<double> pressure) {
    final data = pressure.where((p) => p.isFinite && p > 0 && p <= 1).toList()
      ..sort();
    if (data.length < 24) return null;
    final low = data[(data.length * 0.08).floor()];
    final high = data[(data.length * 0.92).floor()];
    if (high - low < 0.08) return null;
    return StylusCalibration(low, high);
  }

  static StylusCalibration? parse(String stored) {
    final parts = stored.split(',');
    if (parts.length != 2) return null;
    final a = double.tryParse(parts.first);
    final b = double.tryParse(parts.last);
    if (a == null || b == null || !a.isFinite || !b.isFinite ||
        a < 0 || b > 1 || b - a < 0.08) return null;
    return StylusCalibration(a, b);
  }

  String encode() => '$light,$firm';

  // Leave headroom on both ends. Blend the original response back in to
  // avoid clipping light dots and the heavier downstrokes of Chinese writing.
  double apply(double raw) {
    final normalized = ((raw - light) / (firm - light)).clamp(0.0, 1.0);
    return 0.25 * raw.clamp(0.0, 1.0) + 0.75 * (0.08 + 0.84 * normalized);
  }
}
