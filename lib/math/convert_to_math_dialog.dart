import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/math/math_recognizer.dart';
import 'package:saber/math/model_downloader.dart';
import 'package:saber/math/selection_geometry.dart';

/// The equation to put on the page.
class const ConvertedMath({
  required final String latex,
  required final Uint8List png,

  /// The size of the equation, before scaling it to fit the page.
  required final Size size,
});

/// Converts [strokes] to an equation, and lets the user check and fix it.
/// Returns null if the user cancels.
Future<ConvertedMath?> showConvertToMathDialog(
  BuildContext context, {
  required List<Stroke> strokes,
  required Color color,
}) => showDialog<ConvertedMath>(
  context: context,
  barrierDismissible: false,
  builder: (context) => ConvertToMathDialog(strokes: strokes, color: color),
);

enum _Stage { checking, needsDownload, downloading, converting, ready }

class ConvertToMathDialog extends StatefulWidget {
  const new({
    super.key,
    required this.strokes,
    required this.color,
    this.initialLatex,
  });

  final List<Stroke> strokes;
  final Color color;

  /// Skips the conversion. Used by tests.
  final String? initialLatex;

  @override
  State<ConvertToMathDialog> createState() => _ConvertToMathDialogState();
}

class _ConvertToMathDialogState extends State<ConvertToMathDialog> {
  static final log = Logger('ConvertToMathDialog');
  static const _pixelRatio = 4.0;

  final _equationKey = GlobalKey();
  final _latexController = TextEditingController();
  var _stage = _Stage.checking;
  double _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initialLatex = widget.initialLatex;
    if (initialLatex != null) {
      _stage = .ready;
      _latexController.text = initialLatex;
    } else {
      _start();
    }
    _latexController.addListener(_onLatexChanged);
  }

  @override
  void dispose() {
    _latexController.dispose();
    super.dispose();
  }

  void _onLatexChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _start() async {
    final downloaded = await MathRecognizer.isDownloaded();
    if (!mounted) return;
    if (downloaded) {
      await _convert();
    } else {
      setState(() => _stage = .needsDownload);
    }
  }

  Future<void> _download() async {
    setState(() {
      _stage = .downloading;
      _progress = 0;
      _error = null;
    });
    try {
      await MathRecognizer.download(
        onProgress: (progress) {
          // Don't rebuild for every tiny piece of the download
          if (!mounted || progress - _progress < 0.01 && progress < 1) return;
          setState(() => _progress = progress);
        },
        isCancelled: () => !mounted,
      );
      if (mounted) await _convert();
    } catch (e, st) {
      log.warning('Could not download the maths model', e, st);
      if (!mounted) return;
      setState(() {
        _stage = .needsDownload;
        _error = e is ModelDownloadException
            ? e.message
            : ModelDownloadException.notSaved.message;
      });
    }
  }

  Future<void> _convert() async {
    setState(() {
      _stage = .converting;
      _error = null;
    });
    String latex = '';
    String? error;
    try {
      latex = await MathRecognizer.recognize([
        for (final stroke in widget.strokes)
          [for (final p in inkPointsOf(stroke)) Point(p.dx, p.dy)],
      ]);
      if (latex.isEmpty) error = "Couldn't read this. You can type it below.";
    } catch (e, st) {
      log.severe('Could not convert ink to maths', e, st);
      error = "Couldn't convert this. You can type it below.\n$e";
    }
    if (!mounted) return;
    setState(() {
      _stage = .ready;
      _error = error;
    });
    _latexController.text = latex;
  }

  Future<void> _insert() async {
    final boundary =
        _equationKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final size = boundary.size;
    final image = await boundary.toImage(pixelRatio: _pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (!mounted || data == null) return;
    Navigator.of(context).pop(
      ConvertedMath(
        latex: _latexController.text.trim(),
        png: data.buffer.asUint8List(),
        size: size,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final latex = _latexController.text.trim();
    final equation = Math.tex(
      latex,
      mathStyle: MathStyle.display,
      textStyle: TextStyle(fontSize: 32, color: widget.color),
    );
    final isValid = latex.isNotEmpty && equation.parseError == null;
    final error = _error;

    return AlertDialog(
      title: const Text('Convert to Math'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            _Paper(
              height: 110,
              child: CustomPaint(
                painter: _InkPainter(widget.strokes),
                size: Size.infinite,
              ),
            ),
            const SizedBox(height: 12),
            ...switch (_stage) {
              .checking => const [LinearProgressIndicator()],
              .needsDownload => const [
                Text(
                  'The first time, this needs to download a '
                  '${MathRecognizer.downloadSizeMb} MB maths model. '
                  'After that it works offline.',
                ),
              ],
              .downloading => [
                Text('Downloading… ${(_progress * 100).round()}%'),
                const SizedBox(height: 8),
                // The last part is checking and unpacking, with no progress.
                LinearProgressIndicator(value: _progress < 1 ? _progress : null),
              ],
              .converting => const [
                Text('Converting…'),
                SizedBox(height: 8),
                LinearProgressIndicator(),
              ],
              .ready => [
                _Paper(
                  height: 110,
                  child: isValid
                      ? FittedBox(
                          fit: .scaleDown,
                          child: RepaintBoundary(
                            key: _equationKey,
                            child: Padding(
                              padding: const .all(4),
                              child: equation,
                            ),
                          ),
                        )
                      : Center(
                          child: Text(
                            latex.isEmpty ? '' : "This LaTeX isn't valid yet",
                            style: const TextStyle(color: Colors.black54),
                          ),
                        ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _latexController,
                  minLines: 1,
                  maxLines: 4,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    labelText: 'LaTeX',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            },
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error, style: TextStyle(color: ColorScheme.of(context).error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        if (_stage == .needsDownload)
          FilledButton(onPressed: _download, child: const Text('Download')),
        if (_stage == .ready)
          FilledButton(
            onPressed: isValid ? _insert : null,
            child: const Text('Replace'),
          ),
      ],
    );
  }
}

class _Paper extends StatelessWidget {
  const new({required this.height, required this.child});

  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    padding: const .all(8),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: Colors.black26),
      borderRadius: BorderRadius.circular(8),
    ),
    child: child,
  );
}

/// Draws only the selected strokes, in black on white.
class _InkPainter extends CustomPainter {
  const new(this.strokes);

  final List<Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = inkBoundsOf(strokes);
    if (bounds == null) return;
    final scale = min(
      1.0,
      min(size.width / bounds.width, size.height / bounds.height),
    );
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-bounds.center.dx, -bounds.center.dy);
    for (final stroke in strokes) {
      final paint = Paint()..color = Colors.black;
      if (stroke.isShape) {
        paint
          ..style = .stroke
          ..strokeWidth = stroke.options.size;
      }
      canvas.drawPath(stroke.highQualityPath, paint);
    }
  }

  @override
  bool shouldRepaint(_InkPainter oldDelegate) => strokes != oldDelegate.strokes;
}
