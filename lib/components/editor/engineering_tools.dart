import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/editor/engineering_figure.dart';
import 'package:stow_plain/stow_plain.dart';

Future<Uint8List?> showEngineeringTools(BuildContext context) =>
    showDialog<Uint8List>(
      context: context,
      builder: (_) => const _EngineeringTools(),
    );

const _formulas = <String, String>{
  '平面力系平衡': 'ΣFₓ = 0   ΣFᵧ = 0   ΣM = 0',
  '集中力矩（大小）': 'M = F · d',
  '轴向正应力': 'σ = F / A',
  '单轴线弹性': 'σ = E · ε',
  '圆轴扭转': 'τ = T · ρ / Iₚ',
  '梁弯曲正应力': 'σ = −M · y / I',
  '矩形截面形心惯性矩': 'I = b · h³ / 12',
  '简支梁跨中力最大弯矩': 'Mₘₐₓ = F · L / 4',
  '简支梁满跨均布最大弯矩': 'Mₘₐₓ = q · L² / 8',
  '转轴功率': 'P = T · ω',
  '转速换算（r/min）': 'ω = 2π · n / 60',
  '动能': 'Eₖ = m · v² / 2',
};

final _library = PlainStow<List<String>>('engineeringFormulas', <String>[]);

class _EngineeringTools extends StatefulWidget {
  const _EngineeringTools();

  @override
  State<_EngineeringTools> createState() => _EngineeringToolsState();
}

class _EngineeringToolsState extends State<_EngineeringTools> {
  final _caption = TextEditingController();
  final _scroll = ScrollController();
  DiagramType _type = DiagramType.beam;
  var _angle = 45.0;
  var _rotation = 0.0;
  var _weight = 2.0;
  var _scale = 1.0;
  var _value = 1.0;
  var _shift = 0.0;
  var _span = 6.0;
  var _distance = 2.0;
  var _load = 12.0;
  var _snap = true;
  var _clockwise = false;
  var _reactions = true;
  var _saving = false;
  var _failure = false;
  var _ink = const Color(0xff1b4143);

  @override
  void dispose() {
    _caption.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _select(DiagramType type) {
    FocusScope.of(context).unfocus();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() {
      _type = type;
      _angle = type == DiagramType.circle ? 360 : 45;
      _rotation = 0;
      _value = switch (type) {
        .circle => 120,
        .parallel => 64,
        .parabola => .5,
        _ => 1,
      };
      _shift = 0;
      _caption.text = type.label;
      _failure = false;
    });
  }

  EngineeringFigure get _figure => EngineeringFigure(
    _type,
    angle: _angle,
    weight: _weight,
    rotation: _rotation,
    label: _caption.text.trim(),
    scale: _scale,
    value: _value,
    shift: _shift,
    clockwise: _clockwise,
    showReactions: _reactions,
    beam: SimplySupportedBeam(span: _span, load: _load, distance: _distance),
    ink: _ink,
  );

  Future<void> _insert() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final data = await _figure.png();
      if (mounted) Navigator.of(context).pop(data);
    } catch (_) {
      if (mounted)
        setState(() {
          _saving = false;
          _failure = true;
        });
    }
  }

  Widget _slider(
    String title,
    double value,
    double min,
    double max,
    int steps,
    ValueChanged<double> change, {
    String suffix = '',
    String? summary,
  }) {
    final label = summary ?? '${engineeringNumber(value)}$suffix';
    return Row(
      children: [
        Text(title),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: steps,
            label: label,
            semanticFormatterCallback: (n) =>
                '$title ${engineeringNumber(n)}$suffix',
            onChanged: (n) => setState(() => change(n)),
          ),
        ),
        SizedBox(
          width: 64,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(label),
          ),
        ),
      ],
    );
  }

  Widget _check(String name, bool selected, ValueChanged<bool> onChange) =>
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(name),
        value: selected,
        onChanged: (v) => setState(() => onChange(v ?? false)),
      );

  Widget _formulaList() {
    final text = _caption.text.trim();
    return ValueListenableBuilder<List<String>>(
      valueListenable: _library,
      builder: (context, favorites, _) {
        final saved = favorites.contains(text);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextButton.icon(
              onPressed: text.isEmpty
                  ? null
                  : () async {
                      await _library.waitUntilRead();
                      final existing = _library.value;
                      _library.value = existing.contains(text)
                          ? [
                              for (final f in existing)
                                if (f != text) f,
                            ]
                          : [text, ...existing];
                    },
              icon: Icon(
                saved ? Icons.star_rounded : Icons.star_border_rounded,
              ),
              label: Text(saved ? '取消收藏' : '收藏当前公式'),
            ),
            if (favorites.isNotEmpty) ...[
              const Text('我的收藏', style: TextStyle(fontWeight: FontWeight.w600)),
              for (final favorite in favorites)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _caption.text = favorite),
                    child: Text(favorite),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            const Text('常用公式', style: TextStyle(fontWeight: FontWeight.w600)),
            for (final entry in _formulas.entries)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(entry.key),
                subtitle: Text(entry.value),
                onTap: () => setState(() => _caption.text = entry.value),
              ),
          ],
        );
      },
    );
  }

  Widget _settings() {
    final type = _type;
    final beam = _figure.beam;
    final formula = type == DiagramType.formula;
    return Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!formula)
              Wrap(
                spacing: 6,
                runSpacing: 2,
                children: [
                  for (final tool in DiagramType.values.where(
                    (e) => e.group == type.group,
                  ))
                    ChoiceChip(
                      selected: tool == type,
                      showCheckmark: false,
                      label: Text(tool.title),
                      onSelected: (_) => _select(tool),
                    ),
                ],
              ),
            const SizedBox(height: 12),
            if (type.label.isNotEmpty)
              TextField(
                key: ValueKey(type),
                controller: _caption,
                maxLength: formula ? 60 : 20,
                decoration: InputDecoration(
                  labelText: formula ? '编辑或输入公式' : '标注文字',
                  isDense: true,
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
              ),
            if (type == DiagramType.beam) ...[
              const Text('单个竖直集中力，忽略梁自重。'),
              _slider('跨度', _span, 2, 20, 36, (n) {
                _span = n;
                _distance = _distance.clamp(.5, n - .5);
              }, suffix: ' m'),
              _slider(
                '距 A',
                _distance,
                .5,
                _span - .5,
                ((_span - 1) * 2).round(),
                (n) => _distance = n,
                suffix: ' m',
              ),
              _slider('载荷', _load, 1, 100, 99, (n) => _load = n, suffix: ' kN'),
              _check('显示竖直反力', _reactions, (v) => _reactions = v),
              if (_reactions)
                Text(
                  'A 端 ${engineeringNumber(beam.left)} kN    B 端 ${engineeringNumber(beam.right)} kN',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
            ],
            if (type == DiagramType.moment)
              _check('顺时针', _clockwise, (v) => _clockwise = v),
            if (type == DiagramType.triangle)
              _slider('底角', _angle, 30, 60, 2, (v) => _angle = v, suffix: '°'),
            if (type == DiagramType.angle)
              _slider(
                '夹角',
                _angle,
                0,
                180,
                180,
                (v) => _angle = v,
                suffix: '°',
              ),
            if (type == DiagramType.circle) ...[
              _slider('半径', _value, 20, 140, 120, (v) => _value = v),
              _slider(
                '圆弧',
                _angle,
                1,
                360,
                359,
                (v) => _angle = v,
                suffix: '°',
              ),
            ],
            if (type == DiagramType.parallel)
              _slider('间距', _value, 8, 168, 160, (v) => _value = v),
            if (type == DiagramType.ruler) const Text('等分刻度仅供作图，不代表屏幕实际长度。'),
            if (type.group == DiagramGroup.plots &&
                type != DiagramType.axes) ...[
              Text(
                _figure.equation,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
              _slider('系数', _value, -3, 3, 60, (n) => _value = n),
              _slider('平移', _shift, -3, 3, 60, (n) => _shift = n),
              if (type == DiagramType.sine || type == DiagramType.cosine)
                const Text('横轴以弧度为单位。'),
            ],
            if (!formula) ...[
              const Divider(height: 24),
              if (type != DiagramType.beam) ...[
                _slider(
                  '旋转',
                  _rotation,
                  -180,
                  180,
                  _snap ? 24 : 360,
                  (v) => _rotation = snapEngineeringAngle(v, snap: _snap),
                  suffix: '°',
                ),
                _check('每 15° 吸附', _snap, (v) {
                  _snap = v;
                  _rotation = snapEngineeringAngle(_rotation, snap: v);
                }),
              ],
              _slider('线宽', _weight, 1, 5, 8, (v) => _weight = v),
            ],
            _slider(
              '大小',
              _scale,
              .5,
              1.5,
              10,
              (v) => _scale = v,
              summary: '${(_scale * 100).round()}%',
            ),
            Wrap(
              spacing: 3,
              children: [
                for (final (color, name) in const [
                  (Color(0xff1b4143), '墨绿'),
                  (Color(0xff26303b), '深灰'),
                  (Color(0xff245aa0), '墨蓝'),
                  (Color(0xffb34a38), '朱红'),
                  (Color(0xfff3f1df), '浅色墨水'),
                ])
                  IconButton(
                    tooltip: name,
                    onPressed: () => setState(() => _ink = color),
                    icon: Container(
                      width: 25,
                      height: 25,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color,
                        border: Border.all(color: const Color(0xff87928e)),
                      ),
                      child: color == _ink
                          ? Icon(
                              Icons.check_rounded,
                              color: color.computeLuminance() > .5
                                  ? Colors.black
                                  : Colors.white,
                              size: 17,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
            if (formula) _formulaList(),
          ],
        ),
      ),
    );
  }

  Widget _preview() {
    final figure = _figure;
    final inverse = _ink.computeLuminance() > .5;
    final beam = _type == DiagramType.beam;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: inverse ? const Color(0xff213036) : const Color(0xfffffefa),
        border: Border.all(color: const Color(0x40869289)),
        borderRadius: const BorderRadius.all(Radius.circular(14)),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final maxSize = figure.bounds;
          final fit = math.min(
            box.maxWidth / maxSize.width,
            box.maxHeight / maxSize.height,
          );
          final size = maxSize * fit * (_scale / 1.5);
          void position(Offset offset) {
            final dx = offset.dx - box.maxWidth / 2;
            if (size.width <= 0) return;
            final fraction = .5 + dx * maxSize.width / (436 * size.width);
            setState(
              () => _distance = ((_span * fraction * 2).round() / 2).clamp(
                .5,
                _span - .5,
              ),
            );
          }

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: beam ? (event) => position(event.localPosition) : null,
            onHorizontalDragUpdate: beam
                ? (event) => position(event.localPosition)
                : null,
            child: Center(
              child: Semantics(
                label: beam ? '简支梁预览，左右拖动可移动载荷' : '${_type.title}预览',
                image: true,
                child: CustomPaint(size: size, painter: figure),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final cs = ColorScheme.of(context);
    final accent = dark ? const Color(0xff9bdbca) : const Color(0xff14675c);
    final empty = _type == DiagramType.formula && _caption.text.trim().isEmpty;
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      backgroundColor: dark ? cs.surface : const Color(0xfff6f6f1),
      child: SizedBox(
        width: 980,
        height: 635,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= 652;
              final tiny = box.maxHeight < 300;
              return Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: '关闭工程工具',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                      Expanded(
                        child: Text(
                          _failure ? '生成失败，请重试' : '工程工具',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: dark ? Colors.black : Colors.white,
                        ),
                        onPressed: _saving || empty ? null : _insert,
                        child: Text(_saving ? '生成中' : '插入笔记'),
                      ),
                    ],
                  ),
                  if (!tiny)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final group in DiagramGroup.values)
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: group == _type.group
                                    ? accent
                                    : cs.onSurfaceVariant,
                                backgroundColor: group == _type.group
                                    ? accent.withValues(alpha: .11)
                                    : null,
                              ),
                              onPressed: () => _select(
                                DiagramType.values.firstWhere(
                                  (type) => type.group == group,
                                ),
                              ),
                              child: Text(group.title),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: wide
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: _preview()),
                              SizedBox(width: 320, child: _settings()),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!tiny)
                                SizedBox(
                                  height: (box.maxHeight * .32).clamp(
                                    104.0,
                                    255.0,
                                  ),
                                  child: _preview(),
                                ),
                              const SizedBox(height: 6),
                              Expanded(child: _settings()),
                            ],
                          ),
                  ),
                  if (!tiny)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _type == DiagramType.beam
                            ? '拖动图中的载荷可改变位置。插入后为透明图片。'
                            : '插入后为透明图片，可用套索移动或缩放。',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
