import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:pdfrx/pdfrx.dart';

final _log = Logger('PdfFontFallback');

/// 中文 PDF 里常见但通常未嵌入的中文字体名。
///
/// 这些名字会原样出现在 PDF 的字体描述中。pdfrx/PDFium 的字体替代
/// 按字体名精确匹配，因此需要把这些名字显式映射到设备上真实存在的
/// 简体中文字体，否则导入的 PDF 可能缺字或退化为日文字形/拉伸变形。
const _cjkFontAliases = <String>[
  // Windows 简体中文字体（含常见粗体 / GB2312 变体）
  'SimSun',
  'SimSun-Bold',
  'NSimSun',
  'SimHei',
  'SimHei-Bold',
  'KaiTi',
  'KaiTi_GB2312',
  'FangSong',
  'FangSong_GB2312',
  'Microsoft YaHei',
  'MicrosoftYaHei',
  'MicrosoftYaHei-Bold',
  'Microsoft YaHei Bold',
  'MicrosoftYaHeiLight',
  'DengXian',
  'DengXian-Bold',
  'DengXian-Light',
  'LiSu',
  'YouYuan',
  // 方正 / 高校试卷常见字体
  'FZSSJW--GB1-0',
  'FZHTJW--GB1-0',
  'FZKTJW--GB1-0',
  'FZFSJW--GB1-0',
  'FZXBSJW--GB1-0',
  'FZDBSJW--GB1-0',
  'FZSSK--GBK1-0',
  'FZHTK--GBK1-0',
  'FZKTK--GBK1-0',
  'FZFSK--GBK1-0',
  // Mac / WPS / Adobe / 思源 / Noto 中文 PostScript 名
  'STSong-Light',
  'STSong',
  'STSongti-SC-Regular',
  'STSongti-SC-Bold',
  'STZhongsong',
  'STHeiti',
  'STHeitiSC-Light',
  'STHeitiSC-Medium',
  'STXihei',
  'STKaiti',
  'STFangsong',
  'PingFangSC-Regular',
  'PingFangSC-Medium',
  'PingFangSC-Semibold',
  'PingFangSC-Light',
  'PingFang SC',
  'Songti SC',
  'Heiti SC',
  'Kaiti SC',
  'SourceHanSansCN-Regular',
  'SourceHanSansCN-Medium',
  'SourceHanSansCN-Bold',
  'SourceHanSansSC-Regular',
  'SourceHanSansSC-Bold',
  'SourceHanSerifCN-Regular',
  'SourceHanSerifCN-Bold',
  'SourceHanSerifSC-Regular',
  'NotoSansSC-Regular',
  'NotoSansSC-Bold',
  'NotoSansCJKsc-Regular',
  'NotoSerifSC-Regular',
  'NotoSerifCJKsc-Regular',
  'AdobeSongStd-Light',
  'AdobeSongStd-Light-Acro',
  'AdobeHeitiStd-Regular',
  'AdobeHeitiStd-Regular-Acro',
  'AdobeKaitiStd-Regular',
  'AdobeFangsongStd-Regular',
  // 繁体中文
  'MSung-Light',
  'MHei-Medium',
  'PMingLiU',
  'MingLiU',
  // 中文名
  '宋体',
  '新宋体',
  '黑体',
  '楷体',
  '仿宋',
  '微软雅黑',
  '等线',
  '等线 Bold',
  '华文中宋',
  '华文宋体',
  '华文仿宋',
  '华文楷体',
  '华文黑体',
  '华文细黑',
  '思源黑体',
  '思源宋体',
  '苹方-简',
  '方正书宋简体',
  '方正黑体简体',
  '方正楷体简体',
  '方正仿宋简体',
  '方正小标宋简体',
  '隶书',
  '幼圆',
];

/// 按优先级排列的 Android 独立简体中文黑体/无衬线候选路径。
///
/// 关键原则：优先选择独立简体中文 TTF/OTF（如小米 HyperOS 的 MiSans、
/// 独立 NotoSansSC/SourceHanSansSC），**不要**优先选 `NotoSansCJK-Regular.ttc`——
/// 因为 Android 的 `.ttc` 字体集合第 0 个字面是日文 (`NotoSansCJKjp`)，
/// PDFium 直接加载 `.ttc` 会导致简体汉字出现日文字形和字宽拉伸变形。
const _sansStaticScCandidates = <String>[
  '/system/fonts/MiSans-Regular.ttf',
  '/system/fonts/MiSans-Normal.ttf',
  '/system/fonts/MiSans-Medium.ttf',
  '/system/fonts/NotoSansSC-Regular.otf',
  '/system/fonts/NotoSansSC-Regular.ttf',
  '/system/fonts/NotoSansCJKsc-Regular.otf',
  '/system/fonts/SourceHanSansSC-Regular.otf',
  '/system/fonts/SourceHanSansCN-Regular.otf',
  '/system/fonts/HarmonyOS_Sans_SC_Regular.ttf',
  '/system/fonts/HYQiHei-65S.otf',
  '/system/fonts/OPPOSans-Regular.ttf',
  '/system/fonts/DroidSansFallbackFull.ttf',
  '/system/fonts/DroidSansFallback.ttf',
];

const _sansBoldScCandidates = <String>[
  '/system/fonts/MiSans-Medium.ttf',
  '/system/fonts/MiSans-Semibold.ttf',
  '/system/fonts/MiSans-Bold.ttf',
  '/system/fonts/NotoSansSC-Bold.otf',
  '/system/fonts/NotoSansSC-Medium.otf',
  '/system/fonts/NotoSansCJKsc-Bold.otf',
  '/system/fonts/SourceHanSansSC-Bold.otf',
  '/system/fonts/SourceHanSansCN-Bold.otf',
  '/system/fonts/HarmonyOS_Sans_SC_Medium.ttf',
  '/system/fonts/HarmonyOS_Sans_SC_Bold.ttf',
];

const _serifStaticScCandidates = <String>[
  '/system/fonts/NotoSerifSC-Regular.otf',
  '/system/fonts/NotoSerifSC-Regular.ttf',
  '/system/fonts/NotoSerifCJKsc-Regular.otf',
  '/system/fonts/SourceHanSerifSC-Regular.otf',
  '/system/fonts/SourceHanSerifCN-Regular.otf',
  '/system/fonts/SongtiSC-Regular.ttf',
];

/// 可变字体候选（依然是简体中文字形，优于日文优先的 `.ttc`）。
const _variableScCandidates = <String>[
  '/system/fonts/MiSansVF.ttf',
  '/system/fonts/NotoSansSC-VF.ttf',
  '/system/fonts/SourceHanSansSC-VF.ttf',
  '/system/fonts/HarmonyOS_Sans_SC.ttf',
];

/// 最后兜底：仅当系统不存在任何独立简体中文字体时再使用 `.ttc`。
const _ttcFallbackCandidates = <String>[
  '/system/fonts/NotoSansCJK-Regular.ttc',
  '/system/fonts/NotoSerifCJK-Regular.ttc',
];

const _cjkFaceKeywords = <String>[
  'song',
  'hei',
  'kai',
  'fang',
  'ming',
  'yahei',
  'cjk',
  'sourcehan',
  'notosanssc',
  'notosanstc',
  'notoserifsc',
  'misans',
  'pingfang',
  'hiragino',
  'yuanti',
  'lishu',
  'youyuan',
  'dengxian',
  'gb2312',
  'gb18030',
  'big5',
  'simsun',
  'simhei',
  'simkai',
  'simfang',
  'fzss',
  'fzht',
  'fzkt',
  'fzfs',
  'fzxb',
  'fzdb',
  'zhongsong',
  'xihei',
  'harmonyos',
];

final _subsetPrefixPattern = RegExp(r'^[A-Za-z]{6}\+');
final _cjkIdeographPattern = RegExp(r'[\u3400-\u9FFF\uF900-\uFAFF]');
final _cjkAliasLowerSet = _cjkFontAliases.map((e) => e.toLowerCase()).toSet();

Future<void>? _configureFuture;
String? _resolvedSansFontPath;
String? _resolvedSerifFontPath;
String? _resolvedBoldFontPath;
final _registeredFaces = <String>{};
final _pendingDynamicRegistrations = <Future<void>>{};

/// 去除 PDF 子集字体的 6 字母前缀，例如 `AAAAAA+SimSun` -> `SimSun`。
String stripPdfFontSubsetPrefix(String face) =>
    face.trim().replaceFirst(_subsetPrefixPattern, '');

/// 判断字体名是否可能是中文字体（支持子集前缀与常见中文字体关键字）。
bool isLikelyCjkFontFace(String face) {
  final stripped = stripPdfFontSubsetPrefix(face);
  if (stripped.isEmpty) return false;
  if (_cjkIdeographPattern.hasMatch(stripped)) return true;
  final lower = stripped.toLowerCase();
  if (_cjkAliasLowerSet.contains(lower)) return true;
  final compact = lower.replaceAll(RegExp(r'[\s\-_,]+'), '');
  for (final keyword in _cjkFaceKeywords) {
    if (compact.contains(keyword)) return true;
  }
  return false;
}

/// 判断中文字体名是否属于宋体/衬线类。
bool isLikelySerifCjkFontFace(String face) {
  final lower = stripPdfFontSubsetPrefix(face).toLowerCase();
  return lower.contains('song') ||
      lower.contains('simsun') ||
      lower.contains('serif') ||
      lower.contains('ming') ||
      lower.contains('fzss') ||
      lower.contains('fzxb') ||
      lower.contains('fzfs') ||
      lower.contains('fang') ||
      lower.contains('kai') ||
      lower.contains('宋') ||
      lower.contains('楷') ||
      lower.contains('仿');
}

/// 判断中文字体名是否属于粗体/中黑类。
bool isLikelyBoldCjkFontFace(String face) {
  final lower = stripPdfFontSubsetPrefix(face).toLowerCase();
  return lower.contains('bold') ||
      lower.contains('heavy') ||
      lower.contains('semibold') ||
      lower.contains('demibold') ||
      lower.contains('medium') ||
      lower.contains('粗') ||
      lower.contains('黑体');
}

/// 从设备现有字体路径列表中挑选最合适的简体中文字体。
///
/// 始终优先独立简体中文 TTF/OTF，其次简体中文可变字体，最后才回退 `.ttc`，
/// 避免 Android `.ttc` 的第 0 个日文字面导致汉字笔画与字宽变形。
String? selectPreferredCjkFontPath(
  List<String> availablePaths, {
  bool serif = false,
  bool bold = false,
}) {
  if (availablePaths.isEmpty) return null;
  final lookup = <String, String>{
    for (final path in availablePaths) path.toLowerCase(): path,
  };

  String? firstMatch(List<String> candidates) {
    for (final candidate in candidates) {
      final hit = lookup[candidate.toLowerCase()];
      if (hit != null) return hit;
    }
    return null;
  }

  if (serif) {
    final exactSerif = firstMatch(_serifStaticScCandidates);
    if (exactSerif != null) return exactSerif;
  }
  if (bold) {
    final exactBold = firstMatch(_sansBoldScCandidates);
    if (exactBold != null) return exactBold;
  }

  final exactSans = firstMatch(_sansStaticScCandidates);
  if (exactSans != null) return exactSans;

  final exactVf = firstMatch(_variableScCandidates);
  if (exactVf != null) return exactVf;

  // 启发式匹配：先找非 .ttc 且非 VF 的简体中文字体，再找 VF，最后才考虑 .ttc。
  bool isStandaloneFont(String lower) =>
      lower.endsWith('.ttf') || lower.endsWith('.otf');
  bool isLikelyScPath(String lower) =>
      lower.contains('misans') ||
      lower.contains('sanssc') ||
      lower.contains('serifsc') ||
      lower.contains('cjksc') ||
      lower.contains('sanscn') ||
      lower.contains('serifcn') ||
      lower.contains('sourcehan') ||
      lower.contains('harmonyos_sans_sc') ||
      lower.contains('hyqihei') ||
      lower.contains('droidsansfallback');
  bool isAvoidWeight(String lower) =>
      lower.contains('italic') ||
      lower.contains('thin') ||
      lower.contains('extralight') ||
      lower.contains('ultralight');

  for (final path in availablePaths) {
    final lower = path.toLowerCase();
    if (isStandaloneFont(lower) &&
        !lower.contains('vf.') &&
        !isAvoidWeight(lower) &&
        isLikelyScPath(lower)) {
      return path;
    }
  }
  for (final path in availablePaths) {
    final lower = path.toLowerCase();
    if (isStandaloneFont(lower) && isLikelyScPath(lower)) {
      return path;
    }
  }

  if (serif) {
    final serifTtc = lookup['/system/fonts/notoserifcjk-regular.ttc'];
    if (serifTtc != null) return serifTtc;
  }
  final ttcFallback = firstMatch(_ttcFallbackCandidates);
  if (ttcFallback != null) return ttcFallback;

  for (final path in availablePaths) {
    final lower = path.toLowerCase();
    if (lower.contains('cjk')) return path;
  }
  return null;
}

/// 等待因打开 PDF 触发的动态缺失字体注册完成；若有新字体完成注册则返回 true。
Future<bool> waitForPendingPdfFontRegistrations({
  Duration timeout = const Duration(milliseconds: 600),
}) async {
  // 给 PDFium 事件流一个事件循环机会投递 MissingFontsEvent。
  await Future<void>.delayed(const Duration(milliseconds: 24));
  if (_pendingDynamicRegistrations.isEmpty) return false;
  final snapshot = _pendingDynamicRegistrations.toList();
  try {
    await Future.wait(snapshot).timeout(timeout);
  } catch (_) {
    // 超时不阻断渲染，已注册成功的字体仍立即生效。
  }
  return true;
}

/// 配置 PDF 渲染的中文字体回退，仅在 Android 上生效。
///
/// 重复调用返回同一个 Future，保证全局只配置一次。
/// 打开 PDF 前 await 此函数可确保字体映射已就绪。
Future<void> configurePdfFontFallback() {
  return _configureFuture ??= _configure();
}

String? _pickFontPathForFace(String face) {
  if (isLikelySerifCjkFontFace(face) && _resolvedSerifFontPath != null) {
    return _resolvedSerifFontPath;
  }
  if (isLikelyBoldCjkFontFace(face) && _resolvedBoldFontPath != null) {
    return _resolvedBoldFontPath;
  }
  return _resolvedSansFontPath;
}

/// 监听已打开的 PDF 文档缺失字体事件，动态把带子集前缀或未预设的
/// 中文字体名（如 `AAAAAA+SimSun`）映射到系统简体中文字体。
void attachPdfMissingFontFallback(PdfDocument document) {
  if (!Platform.isAndroid) return;
  if (_resolvedSansFontPath == null) return;

  document.events.listen((event) {
    if (event is! PdfDocumentMissingFontsEvent) return;
    final pending = <String>[];
    for (final missing in event.missingFonts) {
      final face = missing.face.trim();
      if (face.isEmpty || _registeredFaces.contains(face)) continue;
      final charsetLower = missing.charset.name.toLowerCase();
      final isCjkCharset =
          charsetLower.contains('chinese') ||
          charsetLower.contains('gb') ||
          charsetLower.contains('big5');
      if (isCjkCharset || isLikelyCjkFontFace(face)) {
        _registeredFaces.add(face);
        pending.add(face);
      }
    }
    if (pending.isEmpty) return;
    final task = _registerDynamicFaces(pending);
    _pendingDynamicRegistrations.add(task);
    unawaited(
      task.whenComplete(() => _pendingDynamicRegistrations.remove(task)),
    );
  });
}

Future<void> _registerDynamicFaces(List<String> faces) async {
  final fonts = PdfrxEntryFunctions.instance;
  for (final face in faces) {
    final targetPath = _pickFontPathForFace(face);
    if (targetPath == null) continue;
    try {
      await fonts.addFontFile(face: face, filePath: targetPath);
      _log.info('PdfFontFallback: 动态注册缺失中文字体 $face -> $targetPath');
    } catch (e) {
      _registeredFaces.remove(face);
      _log.warning('PdfFontFallback: 动态注册缺失字体 $face 失败: $e');
    }
  }
}

Future<void> _configure() async {
  if (!Platform.isAndroid) return;

  try {
    await pdfrxFlutterInitialize();
    _log.info('PdfFontFallback: 步骤1 pdfrx 初始化完成');
  } catch (e) {
    _log.warning('PdfFontFallback: 步骤1 pdfrx 初始化失败: $e');
    return;
  }

  final fonts = PdfrxEntryFunctions.instance;

  try {
    await fonts.configureFontEnvironment(
      fontPaths: const ['/system/fonts'],
    );
    _log.info('PdfFontFallback: 步骤2 系统字体目录注册完成');
  } catch (e) {
    _log.warning('PdfFontFallback: 步骤2 注册系统字体目录失败: $e');
  }

  try {
    final availablePaths = _scanSystemFontPaths();
    _resolvedSansFontPath = selectPreferredCjkFontPath(availablePaths);
    _resolvedSerifFontPath =
        selectPreferredCjkFontPath(availablePaths, serif: true) ??
        _resolvedSansFontPath;
    _resolvedBoldFontPath =
        selectPreferredCjkFontPath(availablePaths, bold: true) ??
        _resolvedSansFontPath;
    if (_resolvedSansFontPath == null) {
      _log.warning('PdfFontFallback: 步骤3 未找到系统简体中文字体，中文 PDF 可能仍无法显示');
      return;
    }
    _log.info(
      'PdfFontFallback: 步骤3 选定简体中文字体 '
      'sans=$_resolvedSansFontPath, serif=$_resolvedSerifFontPath, bold=$_resolvedBoldFontPath',
    );
  } catch (e) {
    _log.warning('PdfFontFallback: 步骤3 查找系统 CJK 字体失败: $e');
    return;
  }

  var succeeded = 0;
  var failed = 0;
  Object? firstError;
  for (final alias in _cjkFontAliases) {
    final targetPath = _pickFontPathForFace(alias);
    if (targetPath == null) continue;
    try {
      await fonts.addFontFile(face: alias, filePath: targetPath);
      _registeredFaces.add(alias);
      succeeded++;
    } catch (e) {
      failed++;
      firstError ??= e;
    }
  }
  if (failed == 0) {
    _log.info(
      'PdfFontFallback: 步骤4 简体中文字体回退已配置，$succeeded 个别名 -> $_resolvedSansFontPath',
    );
  } else {
    _log.warning(
      'PdfFontFallback: 步骤4 别名注册 成功$succeeded 失败$failed，首个异常: $firstError',
    );
  }
}

List<String> _scanSystemFontPaths() {
  final found = <String>{};
  for (final path in [
    ..._sansStaticScCandidates,
    ..._sansBoldScCandidates,
    ..._serifStaticScCandidates,
    ..._variableScCandidates,
    ..._ttcFallbackCandidates,
  ]) {
    try {
      if (File(path).existsSync()) found.add(path);
    } catch (_) {
      // 忽略不可读路径。
    }
  }
  try {
    final dir = Directory('/system/fonts');
    if (dir.existsSync()) {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is File) found.add(entity.path);
      }
    }
  } catch (_) {
    // 目录不可读时使用已探测到的静态候选路径。
  }
  return found.toList();
}
