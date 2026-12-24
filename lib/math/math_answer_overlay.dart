import 'package:flutter_math_fork/flutter_math.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/invert_widget.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/math/live_calculator.dart';

/// Shows faint answers beside the sums on a page. Exports don't include them.
class MathAnswerOverlay extends StatelessWidget {
  const new({super.key, required this.page, required this.child});

  final EditorPage page;
  final Widget child;

  /// A digit is about this much of the font size.
  static const digitHeight = 0.65;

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
                Positioned(
                  left: answer.sign.bounds.right + answer.size * 0.3,
                  top: answer.sign.bounds.center.dy - answer.size * 1.5,
                  height: answer.size * 3,
                  child: GestureDetector(
                    behavior: .opaque,
                    onTap: () => answers.onTap?.call(answer),
                    child: Padding(
                      padding: .symmetric(horizontal: answer.size * 0.2),
                      child: Center(
                        widthFactor: 1,
                        child: InvertWidget(
                          invert: invert,
                          child: Math.tex(
                            switch (answer.calculation?.value.toLatex()) {
                              null => '?',
                              // Ask the user to tap and check it
                              final value when answer.reading.isUnsure =>
                                '$value\\;?',
                              final value => value,
                            },
                            textStyle: TextStyle(
                              fontSize: answer.size / digitHeight,
                              color: answer.strokes.last.color.withValues(
                                alpha: 0.5,
                              ),
                            ),
                          ),
                        ),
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
}
