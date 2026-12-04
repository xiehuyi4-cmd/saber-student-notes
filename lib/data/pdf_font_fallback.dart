import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:pdfrx/pdfrx.dart';

final _log = Logger('PdfFontFallback');

/// 中文 PDF 里常见但通常未嵌入的中文字体名。
///
/// 这些名字会原样出现在 PDF 的字体描述中。pdfrx/PDFium 的字体替代
/// 按字体名精确匹配，因此需要把这些名字显式映射到设备上真实存在的
/// CJK 字体，否则导入的 PDF 只剩数字和拉丁字母、汉字全部消失。
const _cjkFontAliases = <String>[
  // Windows 简体中文字体
  'SimSun',
  'NSimSun',
  'SimHei',
  'KaiTi',
  'FangSong',
  'Microsoft YaHei',
  'MicrosoftYaHei',
  // Mac / Adobe 中文 PostScript 名
  'STSong-Light',
  'STHeiti',
  'STKaiti',
  'STFangsong',
  'STSong',
  'AdobeSongStd-Light',
  'AdobeHeitiStd-Regular',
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
];

/// 按优先级排列的 Android 系统 CJK 字体候选路径。
const _cjkFontCandidates = <String>[
  '/system/fonts/NotoSansCJK-Regular.ttc',
  '/system/fonts/NotoSerifCJK-Regular.ttc',
  '/system/fonts/MiSans-Regular.ttf',
  '/system/fonts/HYQiHei-65S.otf',
  '/system/fonts/DroidSansFallbackFull.ttf',
  '/system/fonts/DroidSansFallback.ttf',
  '/system/fonts/NotoSansSC-Regular.otf',
  '/system/fonts/NotoSansCJKsc-Regular.otf',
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
];

final _subsetPrefixPattern = RegExp(r'^[A-Za-z]{6}\+');
final _cjkIdeographPattern = RegExp(r'[\u3400-\u9FFF\uF900-\uFAFF]');
final _cjkAliasLowerSet = _cjkFontAliases.map((e) => e.toLowerCase()).toSet();

Future<void>? _configureFuture;
String? _resolvedCjkFontPath;
final Set<String> _registeredFaces = <String>{};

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

/// 配置 PDF 渲染的中文字体回退，仅在 Android 上生效。
///
/// 重复调用返回同一个 Future，保证全局只配置一次。
/// 打开 PDF 前 await 此函数可确保字体映射已就绪。
Future<void> configurePdfFontFallback() {
  return _configureFuture ??= _configure();
}

/// 监听已打开的 PDF 文档缺失字体事件，动态把带子集前缀或未预设的
/// 中文字体名（如 `AAAAAA+SimSun`）映射到系统 CJK 字体。
void attachPdfMissingFontFallback(PdfDocument document) {
  if (!Platform.isAndroid) return;
  final cjkFont = _resolvedCjkFontPath;
  if (cjkFont == null) return;

  document.events.listen((event) {
    if (event is! PdfDocumentMissingFontsEvent) return;
    final pending = <String>[];
    for (final missing in event.missingFonts) {
      final face = missing.face.trim();
      if (face.isEmpty || _registeredFaces.contains(face)) continue;
      final charsetLower = missing.charset.name.toLowerCase();
      final isCjkCharset = charsetLower.contains('chinese') ||
          charsetLower.contains('gb') ||
          charsetLower.contains('big5');
      if (isCjkCharset || isLikelyCjkFontFace(face)) {
        _registeredFaces.add(face);
        pending.add(face);
      }
    }
    if (pending.isEmpty) return;
    unawaited(_registerDynamicFaces(pending, cjkFont));
  });
}

Future<void> _registerDynamicFaces(List<String> faces, String cjkFont) async {
  final fonts = PdfrxEntryFunctions.instance;
  for (final face in faces) {
    try {
      await fonts.addFontFile(face: face, filePath: cjkFont);
      _log.info('PdfFontFallback: 动态注册缺失中文字体 $face -> $cjkFont');
    } catch (e) {
      _registeredFaces.remove(face);
      _log.warning('PdfFontFallback: 动态注册缺失字体 $face 失败: $e');
    }
  }
}

Future<void> _configure() async {
  if (!Platform.isAndroid) return;

  // 注意：Saber 的日志只 print message，不输出 error/stackTrace，
  // 因此这里每一步都把异常对象直接拼进 message，保证 logcat 可见。
  try {
    await pdfrxFlutterInitialize();
    _log.info('PdfFontFallback: 步骤1 pdfrx 初始化完成');
  } catch (e) {
    _log.warning('PdfFontFallback: 步骤1 pdfrx 初始化失败: $e');
    return;
  }

  final fonts = PdfrxEntryFunctions.instance;

  // 注册系统字体目录，让 PDFium 能按真实字体名找到替代字体。
  // 扫描与字体注册在 pdfrx 的后台 worker 中执行，不阻塞 UI。
  // 只注册 /system/fonts：/data/fonts 需要系统权限，普通应用不可读。
  try {
    await fonts.configureFontEnvironment(
      fontPaths: const ['/system/fonts'],
    );
    _log.info('PdfFontFallback: 步骤2 系统字体目录注册完成');
  } catch (e) {
    // 目录注册失败不阻断后续别名注册，别名映射才是中文显示的关键。
    _log.warning('PdfFontFallback: 步骤2 注册系统字体目录失败: $e');
  }

  // 把 PDF 中常见的中文字体名映射到系统 CJK 字体文件。
  final String cjkFont;
  try {
    final found = _findSystemCjkFont();
    if (found == null) {
      _log.warning('PdfFontFallback: 步骤3 未找到系统 CJK 字体，中文 PDF 可能仍无法显示');
      return;
    }
    cjkFont = found;
    _resolvedCjkFontPath = cjkFont;
    _log.info('PdfFontFallback: 步骤3 找到系统 CJK 字体: $cjkFont');
  } catch (e) {
    _log.warning('PdfFontFallback: 步骤3 查找系统 CJK 字体失败: $e');
    return;
  }

  var succeeded = 0;
  var failed = 0;
  Object? firstError;
  for (final alias in _cjkFontAliases) {
    try {
      await fonts.addFontFile(face: alias, filePath: cjkFont);
      _registeredFaces.add(alias);
      succeeded++;
    } catch (e) {
      failed++;
      firstError ??= e;
    }
  }
  if (failed == 0) {
    _log.info('PdfFontFallback: 步骤4 中文字体回退已配置，$succeeded 个别名 -> $cjkFont');
  } else {
    _log.warning(
      'PdfFontFallback: 步骤4 别名注册 成功$succeeded 失败$failed，首个异常: $firstError',
    );
  }
}

String? _findSystemCjkFont() {
  for (final path in _cjkFontCandidates) {
    try {
      if (File(path).existsSync()) return path;
    } catch (_) {
      // 忽略不可读路径，继续尝试下一个候选。
    }
  }
  // 候选列表未覆盖的设备（部分 MIUI/HyperOS 定制目录），
  // 扫描系统字体目录中文件名含 CJK/MiSans/SourceHan 的字体。
  try {
    final dir = Directory('/system/fonts');
    if (dir.existsSync()) {
      for (final entity in dir.listSync(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.path.toLowerCase();
        if (name.contains('cjk') ||
            name.contains('misans') ||
            name.contains('sourcehan')) {
          return entity.path;
        }
      }
    }
  } catch (_) {
    // 无权限或目录不存在时返回 null，由调用方记录警告。
  }
  return null;
}
