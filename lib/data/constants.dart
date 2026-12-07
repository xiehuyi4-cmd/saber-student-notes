import 'package:material_ui/material_ui.dart';

/// Unified global corner radius across cards, buttons, inputs, and pills.
const kSaberCardRadius = 12.0;

const kSaberBorderWidthInaccessible = 1.0;
const kSaberBorderWidthAccessible = 2.0;

/// Standard ease-out motion tokens (220–260ms).
const kSaberAnimDuration = Duration(milliseconds: 240);
const kSaberPressDuration = Duration(milliseconds: 200);
const kSaberAnimCurve = Curves.easeOutCubic;

/// Whisper-soft diffused elevation shadow (`0px 4px 24px`, warm ink 6% opacity)
/// used on light-mode floating surfaces instead of harsh wireframe borders.
const kSaberSoftShadow = <BoxShadow>[
  BoxShadow(
    color: Color(0x0F1C1915),
    blurRadius: 22,
    offset: Offset(0, 4),
  ),
];

/// Dual-layer physical book-on-desk shadow: tight contact seam + soft ambient
/// lift for notebook cover cards.
const kSaberBookShadow = <BoxShadow>[
  BoxShadow(
    color: Color(0x0E1C1915),
    blurRadius: 3,
    offset: Offset(0, 1),
  ),
  BoxShadow(
    color: Color(0x121C1915),
    blurRadius: 18,
    offset: Offset(0, 8),
  ),
];

/// Slightly deeper elevation for floating action buttons & prominent pills.
const kSaberFloatingShadow = <BoxShadow>[
  BoxShadow(
    color: Color(0x181C1915),
    blurRadius: 24,
    offset: Offset(0, 6),
  ),
];
