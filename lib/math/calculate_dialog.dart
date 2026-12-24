import 'package:flutter_math_fork/flutter_math.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/math/calculator.dart';
import 'package:saber/math/live_calculator.dart';
import 'package:saber/math/math_recognizer.dart';
import 'package:saber/math/model_downloader.dart';
import 'package:saber/math/sum_reader.dart';

/// Returns the answer to write on the page, or null.
Future<String?> showCalculateDialog(
  BuildContext context, {
  required Future<InkReading> Function() readInk,
  required Future<Map<String, CalcNumber>> Function() readValues,
}) => showDialog<String>(
  context: context,
  builder: (context) => CalculateDialog(
    readInk: readInk,
    readValues: readValues,
  ),
);

/// Shows how handwriting was read, and what it works out to.
class CalculateDialog extends StatefulWidget {
  const new({
    super.key,
    required this.readInk,
    required this.readValues,
  });

  final Future<InkReading> Function() readInk;
  final Future<Map<String, CalcNumber>> Function() readValues;
  @override
  State<CalculateDialog> createState() => _CalculateDialogState();
}

class _CalculateDialogState extends State<CalculateDialog> {
  static final log = Logger('CalculateDialog');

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

  void _addToPage() {
    final value = _calculation!.value;
    final fraction = _showFraction ? value.toFractionText() : null;
    Navigator.of(context).pop(fraction ?? value.toPlainText());
  }

  @override
  Widget build(BuildContext context) {
    final calculation = _calculation;
    final value = calculation?.value;
    final fraction = value?.toFractionLatex();
    final showFraction = _showFraction && fraction != null;
    final reading = _controller.text.trim();
    final values = _values;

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
                        child: Math.tex(
                          showFraction ? fraction : value.toLatex(),
                          textStyle: const TextStyle(
                            fontSize: 40,
                            color: Colors.black,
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
        _error = e is ModelDownloadException
            ? e.message
            : ModelDownloadException.notSaved.message;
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
