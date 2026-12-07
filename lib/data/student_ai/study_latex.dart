/// Pure-Dart LaTeX sanitization and Unicode math fallback helpers shared by
/// `StudyResultView` and plain-text Saber note archival.
library;

final _cjkCharPattern = RegExp(r'[\u3000-\u303F\u3400-\u9FFF\uF900-\uFAFF]');
final _unsupportedKatexCommandPattern = RegExp(
  r'\\(because|therefore|begin\{tabular\}|documentclass|usepackage|eqref|notag|tag)',
);

/// Normalizes common LLM LaTeX quirks (full-width punctuation, `\bm`, `\leqslant`,
/// raw degree symbols) so `flutter_math_fork` parses valid equations reliably.
String sanitizeLatexForKatex(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return s;
  s = s
      .replaceAll('\r\n', '\n')
      .replaceAll('，', ', ')
      .replaceAll('。', '. ')
      .replaceAll('：', ': ')
      .replaceAll('；', '; ')
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll('【', '[')
      .replaceAll('】', ']')
      .replaceAll('＝', '=')
      .replaceAll('＋', '+')
      .replaceAll('－', '-')
      .replaceAll('×', r'\times ')
      .replaceAll('÷', r'\div ')
      .replaceAll('≤', r'\le ')
      .replaceAll('≥', r'\ge ')
      .replaceAll('≠', r'\ne ')
      .replaceAll('±', r'\pm ')
      .replaceAll('∞', r'\infty ')
      .replaceAll('°', r'^\circ ')
      .replaceAll(r'\degree', r'^\circ ')
      .replaceAll(r'\leqslant', r'\le ')
      .replaceAll(r'\geqslant', r'\ge ')
      .replaceAll(r'\bm{', r'\boldsymbol{')
      .replaceAll(r'\mbox{', r'\text{')
      .replaceAll(r'\dfrac', r'\frac')
      .replaceAll(r'\tfrac', r'\frac')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ');
  return s.trim();
}

/// Returns true when [tex] contains CJK characters or macros that KaTeX in
/// `flutter_math_fork` cannot render without tofu boxes or parse errors.
bool containsCjkOrUnsupportedForKatex(String tex) {
  if (_cjkCharPattern.hasMatch(tex)) return true;
  if (_unsupportedKatexCommandPattern.hasMatch(tex)) return true;
  return false;
}

const _latexSymbolMap = <String, String>{
  r'\times': '×',
  r'\cdot': '·',
  r'\div': '÷',
  r'\pm': '±',
  r'\mp': '∓',
  r'\leqslant': '≤',
  r'\leq': '≤',
  r'\le': '≤',
  r'\geqslant': '≥',
  r'\geq': '≥',
  r'\ge': '≥',
  r'\neq': '≠',
  r'\ne': '≠',
  r'\approx': '≈',
  r'\equiv': '≡',
  r'\propto': '∝',
  r'\infty': '∞',
  r'\partial': '∂',
  r'\nabla': '∇',
  r'\sum': '∑',
  r'\prod': '∏',
  r'\int': '∫',
  r'\oint': '∮',
  r'\Rightarrow': '⇒',
  r'\implies': '⇒',
  r'\Leftrightarrow': '⇔',
  r'\iff': '⇔',
  r'\rightarrow': '→',
  r'\leftarrow': '←',
  r'\to': '→',
  r'\because': '∵',
  r'\therefore': '∴',
  r'\perp': '⊥',
  r'\parallel': '∥',
  r'\angle': '∠',
  r'\triangle': '△',
  r'\degree': '°',
  r'\circ': '°',
  r'\in': '∈',
  r'\notin': '∉',
  r'\subseteq': '⊆',
  r'\subset': '⊂',
  r'\cup': '∪',
  r'\cap': '∩',
  r'\forall': '∀',
  r'\exists': '∃',
  r'\alpha': 'α',
  r'\beta': 'β',
  r'\gamma': 'γ',
  r'\Gamma': 'Γ',
  r'\delta': 'δ',
  r'\Delta': 'Δ',
  r'\varepsilon': 'ε',
  r'\epsilon': 'ε',
  r'\zeta': 'ζ',
  r'\eta': 'η',
  r'\theta': 'θ',
  r'\Theta': 'Θ',
  r'\lambda': 'λ',
  r'\Lambda': 'Λ',
  r'\mu': 'μ',
  r'\nu': 'ν',
  r'\xi': 'ξ',
  r'\pi': 'π',
  r'\Pi': 'Π',
  r'\rho': 'ρ',
  r'\sigma': 'σ',
  r'\Sigma': 'Σ',
  r'\tau': 'τ',
  r'\varphi': 'φ',
  r'\phi': 'φ',
  r'\Phi': 'Φ',
  r'\chi': 'χ',
  r'\psi': 'ψ',
  r'\Psi': 'Ψ',
  r'\omega': 'ω',
  r'\Omega': 'Ω',
  r'\ldots': '…',
  r'\cdots': '⋯',
  r'\dots': '…',
  r'\sin': 'sin',
  r'\cos': 'cos',
  r'\tan': 'tan',
  r'\cot': 'cot',
  r'\sec': 'sec',
  r'\csc': 'csc',
  r'\arcsin': 'arcsin',
  r'\arccos': 'arccos',
  r'\arctan': 'arctan',
  r'\ln': 'ln',
  r'\log': 'log',
  r'\lg': 'lg',
  r'\exp': 'exp',
  r'\lim': 'lim',
  r'\max': 'max',
  r'\min': 'min',
};

const _superscriptMap = <String, String>{
  '0': '⁰',
  '1': '¹',
  '2': '²',
  '3': '³',
  '4': '⁴',
  '5': '⁵',
  '6': '⁶',
  '7': '⁷',
  '8': '⁸',
  '9': '⁹',
  '+': '⁺',
  '-': '⁻',
  'n': 'ⁿ',
};

const _subscriptMap = <String, String>{
  '0': '₀',
  '1': '₁',
  '2': '₂',
  '3': '₃',
  '4': '₄',
  '5': '₅',
  '6': '₆',
  '7': '₇',
  '8': '₈',
  '9': '₉',
  '+': '₊',
  '-': '₋',
};

String _convertSimpleSuper(String content) {
  if (content == r'\circ' || content == '°') return '°';
  final buf = StringBuffer();
  for (final ch in content.split('')) {
    final mapped = _superscriptMap[ch];
    if (mapped == null) return '^($content)';
    buf.write(mapped);
  }
  return buf.toString();
}

String _convertSimpleSub(String content) {
  final buf = StringBuffer();
  for (final ch in content.split('')) {
    final mapped = _subscriptMap[ch];
    if (mapped == null) return '_$content';
    buf.write(mapped);
  }
  return buf.toString();
}

/// Converts LaTeX expressions (including CJK-embedded or malformed TeX) into
/// clean, human-readable Unicode mathematics instead of raw `\frac`/`\text` noise.
String latexToReadableUnicode(String raw) {
  var s = raw.trim();
  if (s.isEmpty) return '';

  // Remove alignment environments & wrappers cleanly.
  s = s
      .replaceAll(RegExp(r'\\begin\{[a-zA-Z*]+\}'), '')
      .replaceAll(RegExp(r'\\end\{[a-zA-Z*]+\}'), '')
      .replaceAll(r'\\', '\n')
      .replaceAll('&', ' ')
      .replaceAll(r'\left', '')
      .replaceAll(r'\right', '')
      .replaceAll(r'\displaystyle', '')
      .replaceAll(r'\quad', '  ')
      .replaceAll(r'\qquad', '   ')
      .replaceAll(r'\,', ' ')
      .replaceAll(r'\;', ' ')
      .replaceAll(r'\:', ' ')
      .replaceAll(r'\!', '')
      .replaceAll(r'\ ', ' ');

  // Unwrap text/style wrappers iteratively to handle nested braces.
  final wrapperPattern = RegExp(
    r'\\(?:text|mathrm|mathbf|boldsymbol|textbf|textit|operatorname|mbox|boxed|mathit|mathsf|mathcal|bm)\{([^{}]*)\}',
  );
  for (var i = 0; i < 4; i++) {
    final next = s.replaceAllMapped(wrapperPattern, (m) => m.group(1)!);
    if (next == s) break;
    s = next;
  }

  // Convert \frac{a}{b} / \dfrac{a}{b} / \tfrac{a}{b} iteratively.
  final fracPattern = RegExp(
    r'\\(?:d|t)?frac\{([^{}]+)\}\{([^{}]+)\}',
  );
  for (var i = 0; i < 4; i++) {
    final next = s.replaceAllMapped(fracPattern, (m) {
      final num = m.group(1)!.trim();
      final den = m.group(2)!.trim();
      final simpleNum = num.length <= 3 && !num.contains(' ') && !num.contains('+') && !num.contains('-');
      final simpleDen = den.length <= 3 && !den.contains(' ') && !den.contains('+') && !den.contains('-');
      return '${simpleNum ? num : '($num)'}/${simpleDen ? den : '($den)'}';
    });
    if (next == s) break;
    s = next;
  }

  // Convert \sqrt[n]{x} and \sqrt{x}.
  s = s.replaceAllMapped(
    RegExp(r'\\sqrt\[([^\]]+)\]\{([^{}]+)\}'),
    (m) => '${_convertSimpleSuper(m.group(1)!.trim())}√(${m.group(2)!.trim()})',
  );
  s = s.replaceAllMapped(
    RegExp(r'\\sqrt\{([^{}]+)\}'),
    (m) {
      final inner = m.group(1)!.trim();
      return inner.length <= 2 ? '√$inner' : '√($inner)';
    },
  );

  // Convert known LaTeX command tokens (longest commands first).
  final sortedKeys = _latexSymbolMap.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final key in sortedKeys) {
    final escaped = RegExp.escape(key);
    s = s.replaceAll(RegExp('$escaped(?![a-zA-Z])'), _latexSymbolMap[key]!);
  }

  // Convert superscripts and subscripts.
  s = s.replaceAllMapped(
    RegExp(r'\^\{([^{}]+)\}'),
    (m) => _convertSimpleSuper(m.group(1)!.trim()),
  );
  s = s.replaceAllMapped(
    RegExp(r'\^([0-9n°])'),
    (m) => _convertSimpleSuper(m.group(1)!),
  );
  s = s.replaceAllMapped(
    RegExp(r'_\{([^{}]+)\}'),
    (m) => _convertSimpleSub(m.group(1)!.trim()),
  );
  s = s.replaceAllMapped(
    RegExp(r'_([0-9])'),
    (m) => _convertSimpleSub(m.group(1)!),
  );

  // Clean up remaining escaped punctuation & grouping braces.
  s = s
      .replaceAll(r'\{', '{')
      .replaceAll(r'\}', '}')
      .replaceAll(r'\%', '%')
      .replaceAll(r'\$', r'$')
      .replaceAll(RegExp(r'[{}]'), '')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .trim();

  return s;
}
