import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/math/live_calculator.dart';

/// Shows faint answers beside the sums on a page. Exports don't include them.
class MathAnswerOverlay extends StatelessWidget {
  const new({super.key, required this.page, required this.child});

  final EditorPage page;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final answers = MathAnswers.of(page);
    final invert =
        stows.editorAutoInvert.value && Theme.brightnessOf(context) == .dark;
    return Stack(
      fit: .passthrough,
      children: [
        child,
        ValueListenableBuilder(
          valueListenable: answers,
          builder: (context, value, _) => Stack(
            children: [
              for (final answer in value)
                Positioned.fromRect(
                  rect: _areaOf(answer),
                  child: GestureDetector(
                    behavior: .opaque,
                    onTapUp: (details) =>
                        answers.onTap?.call(answer, details.globalPosition),
                    child: InvertWidget(
                      invert: invert,
                      child: CustomPaint(
                        painter: _AnswerPainter(answer, _areaOf(answer)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Leaves space around the answer so that it's easy to tap.
  static Rect _areaOf(MathAnswer answer) {
    final box = answer.box.inflate(answer.size * 0.3);
    return .fromLTRB(box.left, box.top, box.right + answer.size, box.bottom);
  }
}

class _AnswerPainter extends CustomPainter {
  const new(this.answer, this.area);

  final MathAnswer answer;
  final Rect area;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(-area.left, -area.top);
    final color = answer.sign.top.color.withValues(alpha: 0.45);
    // The same strokes that will be put on the page
    for (final Stroke stroke in answer.ink) {
      canvas.drawPath(stroke.highQualityPath, Paint()..color = color);
    }

    void write(String text, Offset position, double fontSize) {
      TextPainter(
          text: TextSpan(
            text: text,
            style: TextStyle(color: color, fontSize: fontSize),
          ),
          textDirection: .ltr,
        )
        ..layout()
        ..paint(canvas, position)
        ..dispose();
    }

    final box = answer.box;
    final calculation = answer.calculation;
    if (calculation == null) {
      write('?', box.topLeft, answer.size);
    } else {
      if (answer.isUnsure) {
        write('?', box.topRight + Offset(answer.size * 0.2, 0), answer.size);
      }
      if (calculation.usesAngles) {
        write(
          stows.mathUseDegrees.value ? 'DEG' : 'RAD',
          box.bottomLeft,
          answer.size * 0.3,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_AnswerPainter oldDelegate) =>
      answer != oldDelegate.answer || area != oldDelegate.area;
}
