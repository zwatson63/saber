import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/partial_eraser.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/has_size.dart';

import 'utils/test_mock_channel_handlers.dart';

const _page = HasSize(Size(1000, 1400));

Stroke _line({double y = 100, StrokeOptions? options}) => Stroke(
  color: Colors.red,
  pressureEnabled: true,
  options: options ?? StrokeOptions(size: 4, isComplete: true),
  pageIndex: 0,
  page: _page,
  toolId: .fountainPen,
)
  ..addPoint(Offset(0, y), 0.2)
  ..addPoint(Offset(100, y), 0.6)
  ..addPoint(Offset(200, y), 0.6);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  FlavorConfig.setup();

  Rect boundsOf(Stroke stroke) => stroke.highQualityPath.getBounds();

  test('Erasing the middle leaves both ends', () {
    final pieces = PartialEraser.cut(
      _line(),
      const Offset(50, 100),
      const Offset(50, 100),
      10,
    )!;
    expect(pieces, hasLength(2));
    // 10 plus some of the line's width
    expect(boundsOf(pieces[0]).left, moreOrLessEquals(0, epsilon: 3));
    expect(boundsOf(pieces[0]).right, moreOrLessEquals(38.8, epsilon: 3));
    expect(boundsOf(pieces[1]).left, moreOrLessEquals(61.2, epsilon: 3));
    expect(boundsOf(pieces[1]).right, moreOrLessEquals(200, epsilon: 3));
    for (final piece in pieces) {
      expect(piece.color, Colors.red);
      expect(piece.toolId, _line().toolId);
      expect(piece.options.size, 4);
    }
  });

  test('Erasing an end, everything, or nothing', () {
    expect(
      PartialEraser.cut(
        _line(),
        const Offset(0, 100),
        const Offset(20, 100),
        10,
      ),
      hasLength(1),
    );
    expect(
      PartialEraser.cut(
        _line(),
        const Offset(0, 100),
        const Offset(200, 100),
        10,
      ),
      isEmpty,
    );
    expect(
      PartialEraser.cut(
        _line(),
        const Offset(50, 130),
        const Offset(50, 130),
        10,
      ),
      isNull,
    );
  });

  test('A fast swipe erases everything along the way', () {
    final strokes = [_line(y: 100), _line(y: 200), _line(y: 300)];
    final eraser = PartialEraser(size: 5)
      ..eraseTo(const Offset(100, 50), strokes)
      ..eraseTo(const Offset(100, 350), strokes);
    expect(strokes, hasLength(6));
    final change = eraser.finish();
    expect(change.removed, hasLength(3));
    expect(change.pieces, hasLength(6));
  });

  test('Cutting a piece again only reports the original stroke', () {
    final original = _line();
    final strokes = [original];
    final eraser = PartialEraser(size: 5)
      ..eraseTo(const Offset(50, 100), strokes)
      ..eraseTo(const Offset(50, 500), strokes)
      ..eraseTo(const Offset(150, 500), strokes)
      ..eraseTo(const Offset(150, 100), strokes);
    expect(strokes, hasLength(3));
    final change = eraser.finish();
    expect(change.removed, [original]);
    expect(change.pieces.toSet(), strokes.toSet());
  });

  test('Only the original ends stay pointed', () {
    final options = StrokeOptions(
      size: 4,
      isComplete: true,
      start: StrokeEndOptions.start(taperEnabled: true),
      end: StrokeEndOptions.end(customTaper: 7),
    );
    final [first, last] = PartialEraser.cut(
      _line(options: options),
      const Offset(50, 100),
      const Offset(50, 100),
      10,
    )!;
    expect(first.options.start.taperEnabled, isTrue);
    expect(first.options.end.taperEnabled, isFalse);
    expect(last.options.start.taperEnabled, isFalse);
    expect(last.options.end.customTaper, 7);
    expect(options.start.taperEnabled, isTrue, reason: 'Needed for undo');
  });

  test('Shapes can be cut, and pieces can be saved', () {
    final circle = CircleStroke(
      color: Colors.black,
      pressureEnabled: false,
      options: StrokeOptions(size: 4),
      pageIndex: 0,
      page: _page,
      toolId: .shapePen,
      center: const Offset(100, 100),
      radius: 50,
    );
    final pieces = PartialEraser.cut(
      circle,
      const Offset(50, 100),
      const Offset(50, 100),
      10,
    )!;
    expect(pieces, hasLength(2));
    for (final piece in pieces) {
      final json = piece.toJson();
      expect(json['shape'], isNull);
      final copy = Stroke.fromJson(
        json,
        fileVersion: 19,
        pageIndex: 0,
        page: _page,
      );
      expect(copy.length, piece.length);
      expect(boundsOf(copy).width, moreOrLessEquals(boundsOf(piece).width, epsilon: 1));
    }
    // It should only have a gap on the left
    expect(
      PartialEraser.cut(
        circle,
        const Offset(100, 100),
        const Offset(100, 100),
        10,
      ),
      isNull,
      reason: "The middle of a circle isn't ink",
    );
  });

  testGoldens('The eraser button offers partial erasing, with undo', (
    tester,
  ) async {
    setupMockPathProvider();
    setupMockPrinting();
    await tester.runAsync(FileManager.init);
    stows.eraserErasesPart.value = false;
    stows.editorFingerDrawing.value = true;
    await tester.pumpWidget(
      TranslationProvider(
        child: ScreenshotApp(
          device: GoldenScreenshotDevices.androidTablet.device,
          home: Editor(),
        ),
      ),
    );
    await tester.pump();
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);
    final center = tester.getCenter(find.byType(Editor));
    Future<void> drag(Offset from, Offset by) async {
      await tester.timedDragFrom(
        from,
        by,
        const Duration(milliseconds: 200),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    List<Stroke> strokes() => editor.coreInfo.pages.first.strokes;

    await drag(center - const Offset(150, 0), const Offset(300, 0));
    expect(strokes(), hasLength(1));
    final original = strokes().single;

    await tester.tap(
      find.byTooltip(t.editor.toolbar.toggleEraser),
      warnIfMissed: false,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Part of stroke'));
    await tester.pump();
    expect(editor.currentTool, isA<PartialEraser>());

    await drag(center - const Offset(0, 100), const Offset(0, 200));
    expect(strokes(), hasLength(2));
    expect(strokes(), isNot(contains(original)));

    editor.undo();
    expect(strokes(), [original]);
    editor.redo();
    expect(strokes(), hasLength(2));
    editor.undo();
    await tester.pump(const Duration(seconds: 1));
    stows.eraserErasesPart.value = false;
  });
}
