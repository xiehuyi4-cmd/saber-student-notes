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

Future<void>? _configureFuture;

/// 配置 PDF 渲染的中文字体回退，仅在 Android 上生效。
///
/// 重复调用返回同一个 Future，保证全局只配置一次。
/// 打开 PDF 前 await 此函数可确保字体映射已就绪。
Future<void> configurePdfFontFallback() {
  return _configureFuture ??= _configure();
}

Future<void> _configure() async {
  if (!Platform.isAndroid) return;
  try {
    await pdfrxFlutterInitialize();
    final fonts = PdfrxEntryFunctions.instance;

    // 注册系统字体目录，让 PDFium 能按真实字体名找到替代字体。
    // 扫描与字体注册在 pdfrx 的后台 worker 中执行，不阻塞 UI。
    await fonts.configureFontEnvironment(
      fontPaths: const ['/system/fonts', '/data/fonts'],
    );

    // 把 PDF 中常见的中文字体名映射到系统 CJK 字体文件。
    final cjkFont = _findSystemCjkFont();
    if (cjkFont == null) {
      _log.warning('PdfFontFallback: 未找到系统 CJK 字体，中文 PDF 可能仍无法显示');
      return;
    }
    for (final alias in _cjkFontAliases) {
      await fonts.addFontFile(face: alias, filePath: cjkFont);
    }
    _log.info('PdfFontFallback: 中文字体回退已配置，使用 $cjkFont');
  } catch (e, st) {
    _log.warning('PdfFontFallback: 中文字体回退配置失败', e, st);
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
