import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/student_scratchpad_store.dart';

class InkLayer {
  new(this.name, {this.visible = true, this.locked = false});
  String name;
  bool visible;
  bool locked;
}

class PageStudio {
  static final _random = Random.secure();
  static String id() => List.generate(16, (_) =>
      _random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  String? anchor;
  String? excerpt;
  String? region;
  int? excerptImage;
  String ensureAnchor() => anchor ??= id();
  final links = <String>{};
  final layers = [InkLayer('正文')];
  var active = 0;
  ScratchpadData? margin;
  ScratchpadData? practice;
  final recordings = <String, String>{};

  bool get empty => anchor == null && excerpt == null && links.isEmpty && margin == null && practice == null &&
      recordings.isEmpty && layers.length == 1 && layers.first.name == '正文' &&
      layers.first.visible && !layers.first.locked;
  InkLayer get writing => layers[active];
  InkLayer layer(int index) => layers[index.clamp(0, layers.length - 1)];
  String encode() => jsonEncode({
    'id': anchor, 'links': links.toList(), 'active': active,
    'excerpt': excerpt, 'region': region, 'image': excerptImage,
    'layers': [for (final layer in layers) [layer.name, layer.visible, layer.locked]],
    'draft': margin?.toJson(), if (practice != null) 'practice': practice!.toJson(), 'audio': recordings,
  });

  static PageStudio decode(Object? raw) {
    final data = PageStudio();
    if (raw is! String) return data;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      data.anchor = map['id'] as String?;
      data.excerpt = map['excerpt'] as String?;
      data.region = map['region'] as String?;
      data.excerptImage = map['image'] as int?;
      data.links.addAll((map['links'] as List).whereType<String>());
      final layers = (map['layers'] as List).map((entry) =>
          InkLayer(entry[0], visible: entry[1], locked: entry[2])).toList();
      if (layers.isNotEmpty) {
        data.layers..clear()..addAll(layers);
        data.active = (map['active'] as int).clamp(0, layers.length - 1);
      }
      if (map['draft'] != null) data.margin = ScratchpadData.fromJson(map['draft']);
      if (map['practice'] != null) data.practice = ScratchpadData.fromJson(map['practice']);
      data.recordings.addAll(Map<String, String>.from(map['audio']));
    } on Object {
      // Keep legacy ink readable even if optional metadata is malformed.
    }
    return data;
  }
}

/// An extrapolated tip is only painted. It never becomes a saved point.
class InkPrediction {
  Offset? _last;
  Offset? _velocity;
  Duration? _time;
  Offset? tip;
  void start(Offset p, Duration? time) {
    _last = p;
    _time = time;
    _velocity = null;
    tip = null;
  }

  void update(Offset p, Duration? time) {
    final dt = time == null || _time == null ? 0 : (time - _time!).inMicroseconds;
    final delta = p - (_last ?? p);
    final previous = _velocity;
    start(p, time);
    if (dt <= 0 || dt > 32000 || delta.distance < 0.6) return;
    final v = delta / (dt / 1000);
    _velocity = v;
    if (previous == null || v.distance < 0.15 ||
        previous.dx * v.dx + previous.dy * v.dy < previous.distance * v.distance * 0.88) return;
    tip = p + v * min(5.0, min(6.0, delta.distance * 0.75) / v.distance);
  }
}
