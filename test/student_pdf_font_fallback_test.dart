import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/pdf_font_fallback.dart';

void main() {
  test('stripPdfFontSubsetPrefix removes 6-letter subset prefixes', () {
    expect(stripPdfFontSubsetPrefix('AAAAAA+SimSun'), 'SimSun');
    expect(stripPdfFontSubsetPrefix('BCDEFG+STSong-Light'), 'STSong-Light');
    expect(stripPdfFontSubsetPrefix('XYZABC+宋体'), '宋体');
    expect(stripPdfFontSubsetPrefix('SimSun'), 'SimSun');
    expect(stripPdfFontSubsetPrefix('ABC+SimSun'), 'ABC+SimSun');
  });

  test('isLikelyCjkFontFace detects Chinese fonts with or without subset prefix', () {
    expect(isLikelyCjkFontFace('SimSun'), isTrue);
    expect(isLikelyCjkFontFace('AAAAAA+SimSun'), isTrue);
    expect(isLikelyCjkFontFace('QWERTY+STSong-Light'), isTrue);
    expect(isLikelyCjkFontFace('ABCDEF+FZSSJW--GB1-0'), isTrue);
    expect(isLikelyCjkFontFace('ZYXWVU+微软雅黑'), isTrue);
    expect(isLikelyCjkFontFace('SourceHanSansSC-Regular'), isTrue);
    expect(isLikelyCjkFontFace('MiSans-Regular'), isTrue);

    expect(isLikelyCjkFontFace('Arial'), isFalse);
    expect(isLikelyCjkFontFace('ABCDEF+Helvetica'), isFalse);
    expect(isLikelyCjkFontFace('Times-Roman'), isFalse);
    expect(isLikelyCjkFontFace(''), isFalse);
  });
}
