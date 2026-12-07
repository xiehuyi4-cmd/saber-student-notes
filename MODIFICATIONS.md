# Modifications Notice (GPL-3.0 Section 5(a))

This repository contains a modified version of **Saber** (upstream v1.38.0, originally created by [Adil Hanney](https://github.com/adil192) and contributors at <https://github.com/saber-notes/saber>, licensed under GNU General Public License v3.0 — see [LICENSE.md](LICENSE.md)).

- **Upstream repository**: <https://github.com/saber-notes/saber> (based on tag `v1.38.0`)
- **Date of modifications**: 2026-12-03 to 2026-12-07
- **Modified by**: `xiehuyi4-cmd` (personal fork)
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
4. **Handwriting Workflow, Pen Feel, Quick Pens & Seamless Exit**:
   - Added customizable pen feel sliders (thinning / smoothing / streamline) with live stroke preview (`lib/components/toolbar/pen_modal.dart`).
   - Added 4 customizable one-tap quick pen preset slots in the editor toolbar (`lib/data/tools/quick_pen_presets.dart`, `lib/components/toolbar/toolbar.dart`).
   - Added touch-only two-finger tap undo and three-finger tap redo in the canvas (`lib/components/canvas/canvas_gesture_detector.dart`).
   - Eliminated blocking save SnackBar and double-back-press when leaving the Editor or Whiteboard (`lib/pages/editor/editor.dart`, `lib/pages/home/whiteboard.dart`, `lib/components/toolbar/save_indicator.dart`).
5. **Home Search, Pinning, Recycle Bin, Batch Multi-File Import, PDF TOC/Bookmarks, Scratchpad, Selection Scale/Recolor, Mistake Exam PDF & Self-Update**:
   - Enabled multi-file selection and headless batch import (`.pdf`, `.sbn`, `.sbn2`, `.sba`) with first-page PDF cover thumbnail generation across Home/Browse import, Editor PDF import, mistake image clipper, and Android `ACTION_SEND_MULTIPLE` sharing (`lib/data/student_batch_import.dart`, `lib/components/home/new_note_button.dart`, `lib/pages/editor/editor.dart`, `lib/main.dart`, `android/app/src/main/AndroidManifest.xml`).
   - Added PDF Table of Contents (outline), direct page-jump input/slider, and per-note page bookmarks in `EditorPageManager` (`lib/components/toolbar/editor_page_manager.dart`).
   - Added multi-mode non-blocking Scratchpad (side dock, bottom dock, translucent draggable floating window, minimize pill, multi-page drafts, pinch-to-zoom 50%–400% & two-finger pan with anchor-preserving viewport math and anti-mistouch raw pointer state machine, floating zoom pill, scale-invariant erasing, adaptive infinite grid/lined paper, and insert-to-note) and Editor quick note switcher (`lib/components/editor/student_scratchpad.dart`, `lib/data/student_scratchpad_store.dart`, `lib/pages/editor/editor.dart`).
   - Added lasso selection proportional scaling with lossless undo/redo (`HistoricScale`) and quick one-tap recolor swatches (`lib/components/toolbar/selection_bar.dart`, `lib/data/editor/editor_history.dart`).
   - Upgraded Home search to full-library recursive search and added a local Recycle Bin with restore/empty support (`lib/data/student_trash.dart`, `lib/components/home/trash_dialog.dart`, `lib/components/home/delete_note_button.dart`, `lib/pages/home/recent_notes.dart`).
   - Added printable A4 Mistake Exam PDF export (questions-only practice sheet or with-solutions review sheet) with CJK-safe rendering (`lib/data/student_ai/study_exam_pdf.dart`, `lib/components/student_ai/study_note_picker.dart`).
   - Refined global light/dark visual style and tablet ergonomics into a cohesive minimalist paper-and-ink aesthetic: bypassed muddy Android wallpaper dynamic colors in favor of a calm default ink-blue (`#2B598A`) accent with pure-white surfaces and unified Material 3 button/chip/segmented themes, upgraded the 5-tab navigation rail with concise labels and live pending-mistake badges, added a Home quick-workspace strip and note-card quick-clip shortcut, built a full-screen Master-Detail `StudyHubPage` (`/home/study`) with inline self-note editing & image lightbox, added an in-Editor related-mistakes side drawer, and redesigned `StudyAiSettingsDialog` with external field labels, Kimi preset, and live connection testing (`lib/components/theming/`, `lib/components/navbar/`, `lib/pages/home/`, `lib/components/student_ai/`, `lib/data/student_ai/`, `lib/pages/editor/editor.dart`).
   - Added toggleable search bar and note pinning on Recent Notes and Browse pages (`lib/pages/home/recent_notes.dart`, `lib/pages/home/browse.dart`, `lib/components/home/preview_card.dart`).
   - Fixed PDF batch-import cover cropping by passing explicit `fullWidth`/`fullHeight`/white background to `pdfrx` page rendering and auto-healing legacy `360px` cropped covers on Home/Editor load; upgraded Android PDF font fallback to prioritize standalone Simplified Chinese TTF/OTF fonts (e.g., HyperOS `MiSans`/`NotoSansSC`) before JP-first `.ttc` collections with expanded Word/WPS/FangZheng aliases; upgraded mistake note clipping to support multi-page checkbox selection (up to 12 pages) and in-dialog page appending; rewrote `StudyResultView` into a full Markdown + LaTeX renderer with CJK-safe Unicode math fallback, tolerant UTF-8 API decoding, and paragraph-aware plain-note pagination (`lib/data/student_batch_import.dart`, `lib/data/pdf_font_fallback.dart`, `lib/components/student_ai/study_clipper.dart`, `lib/components/student_ai/student_ai_dialog.dart`, `lib/components/student_ai/study_result_view.dart`, `lib/data/student_ai/study_latex.dart`, `lib/data/student_ai/study_ai_client.dart`, `lib/data/student_ai/study_prompts.dart`, `lib/components/navbar/left_navbar.dart`).
   - Elevated global minimalist visual design and fixed collapsed rail typography alignment (`1620000`): added one-time migration clearing legacy default yellow (`0xFFFFD32E`) and 6 curated minimalist color presets in `SettingsColor`, established a restrained single-accent (`#2563EB`) + 5-step soft neutral grey system (`#F3F4F6` / `#FAFAFA` / `#1A1A1A` light, `#141518` / `#1C1E22` / 87% contrast dark), unified `12px` radii, `8/16/24/32` spacing, `0px 4px 24px 6%` diffused shadows, consistent linear icons, `TactilePress` micro-scale & haptic feedback, pixel-centered rail labels (`全部笔记` → `笔记`), borderless editorial headers, obsidian/porcelain Home action pills, human-readable date subtitles on gallery note cards, refined empty/delete states, and content-first tucked-toolbar mode when opening existing notes in `Editor`.
   - Added full-screen dark studio cropper, spoiler-masked mistake review cards with one-tap jump to Editor, and external image/photo mistake clipping (`lib/components/student_ai/`).
   - Added one-tap full local ZIP backup and path-safe restore for notes and mistake review data (`lib/data/student_backup.dart`, `lib/pages/home/settings.dart`).
   - Pointed update checker to this fork's GitHub Releases (`lib/components/settings/update_manager.dart`, `lib/components/settings/update_dialog.dart`, `lib/components/settings/app_info.dart`).
6. **Android 16 KB Page-Size Alignment & Private Release Signing**:
   - Vendored `irondash_engine_context` with 16 KiB ELF alignment flags so all ARM64 native libraries meet Android 16 KB page alignment requirements.
   - Added GitHub Actions workflows for automated regression testing and private-key signed ARM64 releases (`.github/workflows/student-public-release.yml`).

## Compliance Notes for Distribution
- Corresponding modified source code is publicly hosted in this repository and archived with each release under GNU GPL-3.0, clearly distinguishing this modified build from official upstream Saber releases.
