import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/save_indicator.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

class const Whiteboard({super.key}) extends StatelessWidget {
  static const filePath = '/_whiteboard';

  static bool needsToAutoClearWhiteboard =
      stows.autoClearWhiteboardOnExit.value;

  static final _whiteboardKey = GlobalKey<EditorState>(
    debugLabel: 'whiteboard',
  );

  static SavingState? get savingState =>
      _whiteboardKey.currentState?.savingState.value;
  static Future<bool> saveBeforeLeaving() async {
    final editorState = _whiteboardKey.currentState;
    if (editorState == null) return true;
    await editorState.saveToFile();
    return editorState.savingState.value == .saved ||
        editorState.coreInfo.readOnly;
  }

  static void triggerSave() {
    final editorState = _whiteboardKey.currentState;
    if (editorState == null) return;
    editorState.saveToFile();
  }

  @override
  Widget build(BuildContext context) {
    return Editor(
      key: _whiteboardKey,
      path: filePath,
      customTitle: t.home.titles.whiteboard,
    );
  }
}
