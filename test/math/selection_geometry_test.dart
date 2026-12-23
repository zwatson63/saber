import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/math/selection_geometry.dart';
import 'package:sbn/has_size.dart';

const _page = HasSize(Size(1000, 1400));

Stroke _stroke() => Stroke(
  color: Colors.black,
  pressureEnabled: true,
  options: StrokeOptions(size: 4, isComplete: true),
  pageIndex: 0,
  page: _page,
  toolId: .fountainPen,
)
  ..addPoint(const Offset(100, 100), 0.3)
  ..addPoint(const Offset(200, 150), 0.6)
  ..addPoint(const Offset(300, 300), 0.9);

SelectResult _select(List<Stroke> strokes) => SelectResult(
  pageIndex: 0,
  strokes: strokes,
  images: const [],
  path: Path()..addRect(const Rect.fromLTRB(100, 100, 300, 300)),
  pageIndexStart: 0,
);

void main() {
  test('Dragging the handle scales a selection around its centre', () {
    final stroke = _stroke();
    final circle = CircleStroke(
      color: Colors.black,
      pressureEnabled: false,
      options: StrokeOptions(size: 4),
      pageIndex: 0,
      page: _page,
      toolId: .shapePen,
      center: const Offset(200, 200),
      radius: 50,
    );
    final rectangle = RectangleStroke(
      color: Colors.black,
      pressureEnabled: false,
      options: StrokeOptions(size: 4),
      pageIndex: 0,
      page: _page,
      toolId: .shapePen,
      rect: const Rect.fromLTRB(100, 100, 300, 300),
    );
    final originalInk = inkPointsOf(stroke);
    final originalBounds = stroke.highQualityPath.getBounds();
    final selection = _select([stroke, circle, rectangle]);

    final resize = SelectionResize.tryStart(
      selection,
      const Offset(300, 300),
      _page.size,
    )!;
    resize.update(const Offset(250, 250));
    final change = resize.finish()!;

    expect(inkPointsOf(stroke), const [
      Offset(150, 150),
      Offset(200, 175),
      Offset(250, 250),
    ]);
    expect(stroke.options.size, 2);
    expect(circle.radius, 25);
    expect(rectangle.rect, const Rect.fromLTRB(150, 150, 250, 250));
    expect(selection.path.getBounds(), const Rect.fromLTRB(150, 150, 250, 250));

    // undo
    change.before.restore();
    expect(inkPointsOf(stroke), originalInk);
    expect(stroke.options.size, 4);
    expect(stroke.highQualityPath.getBounds(), originalBounds);
    expect(circle.radius, 50);
    expect(rectangle.rect, const Rect.fromLTRB(100, 100, 300, 300));

    // redo
    change.after.restore();
    expect(inkPointsOf(stroke).last, const Offset(250, 250));
    expect(stroke.options.size, 2);
  });

  test('Only the handle starts a resize', () {
    final selection = _select([_stroke()]);
    expect(
      SelectionResize.tryStart(selection, const Offset(200, 200), _page.size),
      isNull,
    );
    final tap = SelectionResize.tryStart(
      selection,
      const Offset(300, 300),
      _page.size,
    )!;
    expect(tap.finish(), isNull);
  });

  test('The handle stays on the page', () {
    final path = Path()..addRect(const Rect.fromLTRB(900, 1300, 1200, 1500));
    final handle = SelectionResize.handlePosition(path, _page.size);
    expect((Offset.zero & _page.size).contains(handle), isTrue);
  });
}
