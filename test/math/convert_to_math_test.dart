import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/editor_history.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/math/convert_to_math_dialog.dart';
import 'package:saber/pages/editor/editor.dart';

import '../utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('The dialog previews, edits and returns an equation', (
    tester,
  ) async {
    ConvertedMath? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<ConvertedMath>(
                context: context,
                builder: (_) => const ConvertToMathDialog(
                  strokes: [],
                  color: Colors.black,
                  initialLatex: r'\frac{1}{2}',
                ),
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    FilledButton replace() =>
        tester.widget(find.widgetWithText(FilledButton, 'Replace'));
    expect(replace().onPressed, isNotNull);

    await tester.enterText(find.byType(TextField), r'\frac{1}{');
    await tester.pumpAndSettle();
    expect(replace().onPressed, isNull, reason: 'Invalid LaTeX');

    await tester.enterText(find.byType(TextField), r'F=ma');
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      replace().onPressed!();
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.latex, 'F=ma');
    expect(result!.png.sublist(1, 4), 'PNG'.codeUnits);
    expect(result!.size.width, greaterThan(result!.size.height));
  });

  testGoldens('Replacing ink with an equation is a single undo', (
    tester,
  ) async {
    setupMockPathProvider();
    setupMockPrinting();
    FlavorConfig.setup();
    await tester.runAsync(FileManager.init);
    await tester.pumpWidget(
      TranslationProvider(
        child: ScreenshotApp(
          device: GoldenScreenshotDevices.androidPhone.device,
          home: Editor(),
        ),
      ),
    );
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);

    await tester.timedDrag(
      find.byType(Editor),
      const Offset(50, 0),
      const Duration(milliseconds: 100),
    );
    await tester.pump();
    final page = editor.coreInfo.pages.first;
    final List<Stroke> ink = List.of(page.strokes);
    expect(ink, hasLength(1));

    final image = PngEditorImage(
      id: 1,
      extension: '.png',
      imageProvider: MemoryImage(Uint8List(0)),
      pageIndex: 0,
      pageSize: page.size,
      onMoveImage: null,
      onDeleteImage: null,
      onMiscChange: null,
      assetCache: editor.coreInfo.assetCache,
      dstRect: const Rect.fromLTWH(10, 10, 100, 50),
    );
    page.strokes.clear();
    page.images.add(image);
    editor.history.recordChange(
      HistoricReplace(
        removed: HistoricDelete(strokes: ink, images: const []),
        added: HistoricAdd(strokes: const [], images: [image]),
      ),
    );

    editor.undo();
    expect(editor.coreInfo.pages.first.strokes, ink);
    expect(editor.coreInfo.pages.first.images, isEmpty);

    editor.redo();
    expect(editor.coreInfo.pages.first.strokes, isEmpty);
    expect(editor.coreInfo.pages.first.images, [image]);

    editor.undo();
    await tester.pump();
  });
}
