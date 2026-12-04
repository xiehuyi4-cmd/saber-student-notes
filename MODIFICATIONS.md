# Modifications Notice (GPL-3.0 Section 5(a))

This repository contains a modified version of **Saber** (upstream v1.38.0, originally created by [Adil Hanney](https://github.com/adil192) and contributors at <https://github.com/saber-notes/saber>, licensed under GNU General Public License v3.0 — see [LICENSE.md](LICENSE.md)).

- **Upstream repository**: <https://github.com/saber-notes/saber> (based on tag `v1.38.0`)
- **Date of modifications**: 2026-12-03 to 2026-12-04
- **Modified by**: `xiehuyi4-cmd` (private personal build)
- **Android package ID**: `org.saberstudent.notes` (distinct from upstream `com.adilhanney.saber` to avoid conflicts with official builds)
- **License**: All modifications remain licensed under **GNU GPL-3.0**; upstream copyright notices and license texts are preserved intact.

## Summary of Changes from Upstream Saber v1.38.0
1. **Android PDF Sharing & Chinese Font Fallback**:
   - Normalized Android `ACTION_SEND` / `ACTION_VIEW` `content://` PDF intents (e.g., from WeChat) via background copy to app storage (`MainActivity.kt`, `lib/main.dart`).
   - Added Android CJK font fallback mapping and dynamic `PdfDocumentMissingFontsEvent` registration (including 6-letter subset-prefix fonts such as `AAAAAA+SimSun`) in `lib/data/pdf_font_fallback.dart` and `lib/components/canvas/image/pdf_document_cache.dart`.
2. **Handwriting, Eraser & Study Templates**:
   - Added multi-finger contact tracking to prevent accidental marks/erases during pinch-zoom (`lib/pages/editor/editor.dart`).
   - Improved eraser hit-testing for wide strokes and rectangular outlines while reducing unnecessary repaints (`lib/data/tools/eraser.dart`).
   - Added smoothed display paths for completed strokes at low zoom (`< 0.9`) while preserving eraser geometry (`lib/components/canvas/_stroke.dart`, `lib/components/canvas/_canvas_painter.dart`).
   - Added student paper templates (exercise calculation / mistake review) and Simplified Chinese template labels.
3. **Offline Mistake/Knowledge Clipper & Optional BYOK AI**:
   - Added region/full-page screenshot clipper and offline archival to `/错题本/<学科>` and `/知识点/<学科>` without modifying source notes (`lib/components/student_ai/`, `lib/data/student_ai/`).
   - Added home-screen note picker and date-range batch collection.
   - Added optional user-supplied OpenAI-compatible API (BYOK) multimodal/text streaming client and LaTeX math preview (`flutter_math_fork`, Apache-2.0). No API calls occur unless the user explicitly configures their own key and invokes an AI action.
4. **Android 16 KB Page-Size Alignment & Private Release Signing**:
   - Vendored `irondash_engine_context` with 16 KiB ELF alignment flags so all ARM64 native libraries meet Android 16 KB page alignment requirements.
   - Added GitHub Actions workflows for automated regression testing and private-key signed ARM64 releases (`.github/workflows/student-public-release.yml`).

## Compliance Notes for Distribution
- Hosting and using this repository privately for personal use requires no public disclosure under GPL-3.0.
- If you distribute any compiled APK binary to third parties, you must provide those recipients with the corresponding modified source code under GPL-3.0 (e.g., the source archive attached to the release) and clearly distinguish this modified build from official Saber releases.
