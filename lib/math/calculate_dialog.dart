import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/math/calculator.dart';
import 'package:saber/math/live_calculator.dart';
import 'package:saber/math/math_recognizer.dart';
import 'package:saber/math/sum_reader.dart';

/// A picture of an answer to put on the page.
class const AnswerImage({
  required final Uint8List png,
  required final Size size,
});

Future<AnswerImage?> showCalculateDialog(
  BuildContext context, {
  required Future<InkReading> Function() readInk,
  required Future<Map<String, CalcNumber>> Function() readValues,
  required Color color,
  bool needsEqualsSign = false,
}) => showDialog<AnswerImage>(
  context: context,
  builder: (context) => CalculateDialog(
    readInk: readInk,
    readValues: readValues,
    color: color,
    needsEqualsSign: needsEqualsSign,
  ),
);

/// Shows how handwriting was read, and what it works out to.
class CalculateDialog extends StatefulWidget {
  const new({
    super.key,
    required this.readInk,
    required this.readValues,
    required this.color,
    this.needsEqualsSign = false,
  });

  final Future<InkReading> Function() readInk;
  final Future<Map<String, CalcNumber>> Function() readValues;
  final Color color;

  /// Whether to put an equals sign in front of the answer.
  final bool needsEqualsSign;

  static const fontSize = 40.0;

  /// A digit is about this much of the font size.
  static const digitHeight = 0.65;

  @override
  State<CalculateDialog> createState() => _CalculateDialogState();
}

class _CalculateDialogState extends State<CalculateDialog> {
  static final log = Logger('CalculateDialog');

  final _answerKey = GlobalKey();
  final _controller = TextEditingController();
  var _isReading = true;
  var _isUnsure = false;
  var _showFraction = false;
  Map<String, CalcNumber>? _values;
  Calculation? _calculation;
  String? _error;

  /// Increases with every change, to ignore answers that arrive late.
  int _version = 0;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _read() async {
    var reading = const InkReading('');
    String? error;
    try {
      reading = await widget.readInk();
    } catch (e, st) {
      log.severe('Could not read the ink', e, st);
      error = "Couldn't read this. You can type it above.";
    }
    if (!mounted) return;
    _controller.text = reading.latex;
    if (error == null) await _calculate();
    if (!mounted) return;
    setState(() {
      _isReading = false;
      _isUnsure = reading.isUnsure;
      _error ??= error;
    });
    _controller.addListener(_calculate);
  }

  String? _lastText;
  Future<void> _calculate({bool force = false}) async {
    // The controller also notifies when only the cursor moves
    if (_controller.text == _lastText && !force) return;
    _lastText = _controller.text;
    final version = ++_version;
    Calculation? calculation;
    String? error;
    try {
      calculation = await LiveCalculator.calculateWith(
        () async => _values ??= await widget.readValues(),
        _controller.text,
      );
    } on CalculatorException catch (e) {
      error = e.message;
    } catch (e, st) {
      log.severe('Could not calculate', e, st);
      error = "Couldn't work this out";
    }
    if (!mounted || version != _version) return;
    setState(() {
      _calculation = calculation;
      _error = error;
    });
  }

  Future<void> _addToPage() async {
    final boundary =
        _answerKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final size = boundary.size;
    final image = await boundary.toImage(pixelRatio: 4);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (!mounted || data == null) return;
    Navigator.of(
      context,
    ).pop(AnswerImage(png: data.buffer.asUint8List(), size: size));
  }

  @override
  Widget build(BuildContext context) {
    final calculation = _calculation;
    final value = calculation?.value;
    final fraction = value?.toFractionLatex();
    final showFraction = _showFraction && fraction != null;
    final reading = _controller.text.trim();
    final values = _values;
    final prefix = widget.needsEqualsSign ? '=' : '';

    return AlertDialog(
      title: const Text('Calculate'),
      scrollable: true,
      content: SizedBox(
        width: 480,
        child: _isReading
            ? const Padding(
                padding: .symmetric(vertical: 24),
                child: LinearProgressIndicator(),
              )
            : Column(
                mainAxisSize: .min,
                crossAxisAlignment: .stretch,
                children: [
                  Text('Read as', style: TextTheme.of(context).labelMedium),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: .scaleDown,
                    alignment: .centerLeft,
                    child: Math.tex(
                      reading,
                      mathStyle: .display,
                      textStyle: TextStyle(
                        fontSize: 26,
                        color: ColorScheme.of(context).onSurface,
                      ),
                      onErrorFallback: (_) => Text(reading),
                    ),
                  ),
                  if (_isUnsure)
                    const Text('Some of this was hard to read. Please check it.'),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _controller,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: const InputDecoration(
                      labelText: 'Fix it here if it was misread',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (value != null) ...[
                    Container(
                      padding: const .all(12),
                      alignment: .center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: Colors.black26),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: FittedBox(
                        fit: .scaleDown,
                        child: RepaintBoundary(
                          key: _answerKey,
                          child: Padding(
                            padding: const .all(2),
                            child: Math.tex(
                              '$prefix${showFraction ? fraction : value.toLatex()}',
                              textStyle: TextStyle(
                                fontSize: CalculateDialog.fontSize,
                                color: widget.color,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (fraction != null)
                          FilterChip(
                            label: const Text('Fraction'),
                            selected: showFraction,
                            onSelected: (selected) =>
                                setState(() => _showFraction = selected),
                          ),
                        if (calculation!.usesAngles)
                          for (final degrees in [true, false])
                            ChoiceChip(
                              label: Text(degrees ? 'Degrees' : 'Radians'),
                              selected: stows.mathUseDegrees.value == degrees,
                              onSelected: (_) {
                                stows.mathUseDegrees.value = degrees;
                                _values = null;
                                _calculate(force: true);
                              },
                            ),
                      ],
                    ),
                    if (values != null)
                      for (final name in calculation.usedNames)
                        if (values[name] != null)
                          Padding(
                            padding: const .only(top: 4),
                            child: Align(
                              alignment: .centerLeft,
                              child: Math.tex(
                                '${_nameToLatex(name)}=${values[name]!.toLatex()}',
                              ),
                            ),
                          ),
                    for (final note in calculation.notes)
                      Padding(
                        padding: const .only(top: 4),
                        child: Text(note),
                      ),
                    if (value.isRounded && !showFraction)
                      const Padding(
                        padding: .only(top: 4),
                        child: Text('Rounded'),
                      ),
                  ] else if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(color: ColorScheme.of(context).error),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        if (!_isReading)
          FilledButton(
            onPressed: value == null ? null : _addToPage,
            child: const Text('Add to page'),
          ),
      ],
    );
  }

  static String _nameToLatex(String name) {
    final [letter, ...subscript] = name.split('_');
    return subscript.isEmpty ? letter : '${letter}_{${subscript.join('_')}}';
  }
}

/// Downloads the handwriting model if it's missing.
/// Returns whether it's ready to use.
Future<bool> ensureMathModel(BuildContext context) async {
  if (await MathRecognizer.isDownloaded()) return true;
  if (!context.mounted) return false;
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => const _DownloadDialog(),
      ) ??
      false;
}

class _DownloadDialog extends StatefulWidget {
  const new();

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  double? _progress;
  var _isDownloading = false;
  String? _error;

  Future<void> _download() async {
    setState(() {
      _isDownloading = true;
      _progress = 0;
      _error = null;
    });
    try {
      await MathRecognizer.download(
        onProgress: (progress) {
          final shown = _progress ?? 1;
          if (!mounted || progress - shown < 0.01 && progress < 1) return;
          setState(() => _progress = progress < 1 ? progress : null);
        },
        isCancelled: () => !mounted,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (e, st) {
      Logger('_DownloadDialog').warning('Could not download', e, st);
      if (!mounted) return;
      setState(() {
        _isDownloading = false;
        _error = "Couldn't download it. Check your Wi-Fi and try again.";
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Download the maths model?'),
    content: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        const Text(
          'Reading handwritten maths needs a one-time download of '
          '${MathRecognizer.downloadSizeMb} MB. After that it works offline.',
        ),
        if (_isDownloading) ...[
          const SizedBox(height: 12),
          LinearProgressIndicator(value: _progress),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(_error!, style: TextStyle(color: ColorScheme.of(context).error)),
        ],
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(false),
        child: const Text('Cancel'),
      ),
      if (!_isDownloading)
        FilledButton(onPressed: _download, child: const Text('Download')),
    ],
  );
}
