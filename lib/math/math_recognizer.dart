import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/math/ink_features.dart';
import 'package:saber/math/sum_reader.dart';

/// Turns handwritten maths into LaTeX on this device.
///
/// Uses InkTeX v4-Mini (https://github.com/Wosca/inktex). Its weights are
/// CC BY-NC-SA 4.0 (non-commercial), so they aren't part of this app: they're
/// downloaded once, the first time they're needed. Nothing is ever uploaded.
abstract final class MathRecognizer {
  static final log = Logger('MathRecognizer');

  static const _folderName = 'inktex-v4-mini-onnx-int8';
  static const _sha256 =
      '4d9fed161046c1172922e9904e1ca86c77c1a175cd669b74fd9d4b0b6c774c95';
  static final _url = Uri.parse(
    'https://github.com/Wosca/inktex/releases/download/'
    'v0.8.0-inktex-v4-mini/$_folderName.zip',
  );
  static const downloadSizeMb = 125;

  /// The model is large, so free its memory when it hasn't been used for this long.
  static const _idleTimeout = Duration(minutes: 2);

  static OrtSession? _encoder, _decoder;
  static List<String>? _tokens;
  static Timer? _idleTimer;
  static Future<void> _queue = Future.value();

  static Future<Directory> _modelsDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}/math_model');
  }

  static Future<Directory> _modelDirectory() async =>
      Directory('${(await _modelsDirectory()).path}/$_folderName');

  static Future<bool> isDownloaded() async => (await _modelDirectory()).exists();

  /// Downloads, checks and unpacks the model.
  /// [onProgress] receives a value from 0 to 1.
  static Future<void> download({
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (await isDownloaded()) return;
    final models = await _modelsDirectory();
    await models.create(recursive: true);
    final zip = File('${models.path}/model.zip');
    final unpacked = Directory('${models.path}/unpacking');

    final client = http.Client();
    try {
      final response = await client.send(http.Request('GET', _url));
      if (response.statusCode != 200) {
        throw HttpException('Download failed (${response.statusCode})');
      }
      final total = response.contentLength ?? downloadSizeMb * 1000 * 1000;
      final sink = zip.openWrite();
      int received = 0;
      try {
        await for (final bytes in response.stream) {
          if (isCancelled?.call() ?? false) return;
          sink.add(bytes);
          received += bytes.length;
          onProgress?.call(min(received / total, 1));
        }
      } finally {
        await sink.close();
      }

      final digest = await sha256.bind(zip.openRead()).first;
      if (digest.toString() != _sha256) {
        throw const FormatException('The download was damaged. Please retry.');
      }

      if (await unpacked.exists()) await unpacked.delete(recursive: true);
      final zipPath = zip.path, unpackedPath = unpacked.path;
      await Isolate.run(() => extractFileToDisk(zipPath, unpackedPath));
      // Only a complete model ever gets its final name.
      await Directory(
        '${unpacked.path}/$_folderName',
      ).rename((await _modelDirectory()).path);
    } finally {
      client.close();
      if (await zip.exists()) await zip.delete();
      if (await unpacked.exists()) await unpacked.delete(recursive: true);
    }
  }

  static Future<void> _load() async {
    if (_encoder != null && _decoder != null && _tokens != null) return;
    final path = (await _modelDirectory()).path;
    final manifest = jsonDecode(
      await File('$path/manifest.json').readAsString(),
    );
    _tokens = List<String>.from(manifest['tokenizer']['tokens'] as List);

    final options = OrtSessionOptions(
      intraOpNumThreads: max(1, min(4, Platform.numberOfProcessors ~/ 2)),
    );
    final runtime = OnnxRuntime();
    _encoder ??= await runtime.createSession(
      '$path/encoder_int8.onnx',
      options: options,
    );
    _decoder ??= await runtime.createSession(
      '$path/decoder_step_int8.onnx',
      options: options,
    );
  }

  static Future<void> _unload() async {
    final encoder = _encoder, decoder = _decoder;
    _encoder = _decoder = null;
    await encoder?.close();
    await decoder?.close();
  }

  /// Converts [strokes] to LaTeX. Returns an empty string if there's no ink.
  static Future<String> recognize(List<List<InkPoint>> strokes) =>
      _use((reader) async => tokensToLatex(await reader.read(strokes)));

  /// Reads a sum that has no equals sign in it, taking extra care not to
  /// miss anything.
  static Future<InkReading> recognizeSum(List<List<InkPoint>> strokes) =>
      _use((_) async {
        // ÷ is easily mistaken for =
        final reader = _ModelReader(banned: const {'='});
        try {
          final (tokens, isUnsure) = await SumReader(reader).read(strokes);
          return InkReading(tokensToLatex(tokens), isUnsure: isUnsure);
        } finally {
          await reader.dispose();
        }
      });

  static Future<T> _use<T>(Future<T> Function(_ModelReader reader) job) =>
      _enqueue(() async {
        _idleTimer?.cancel();
        final reader = _ModelReader();
        try {
          await _load();
          return await job(reader);
        } finally {
          await reader.dispose();
          _idleTimer = Timer(_idleTimeout, () => _enqueue(_unload));
        }
      });

  /// Runs one job at a time, so the model is never closed while in use.
  static Future<T> _enqueue<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  static Future<void> _disposeAll(Map<String, OrtValue> values) async {
    for (final value in values.values) await value.dispose();
  }

  static final _command = RegExp(r'^\\[A-Za-z]+$');
  static final _letter = RegExp('^[A-Za-z]');

  /// Joins tokens, keeping a space where a command would swallow a letter.
  static String tokensToLatex(List<String> tokens) {
    final buffer = StringBuffer();
    String? previous;
    for (final token in tokens) {
      if (previous != null &&
          _command.hasMatch(previous) &&
          _letter.hasMatch(token)) {
        buffer.write(' ');
      }
      buffer.write(token);
      previous = token;
    }
    return buffer.toString();
  }
}

/// Runs the model. Remembers the ink that it saw last, because looking at it
/// is the slowest part.
class _ModelReader implements TokenReader {
  new({this.banned = const {}});

  /// Tokens that can't be in the ink.
  final Set<String> banned;

  static const _forwards = 1, _backwards = 2, _end = 3;
  static const _specialTokens = 5;
  static const _layers = 4, _heads = 8, _headDim = 64;
  static const _styleDim = 64;
  static const _maxTokens = 256;

  static List<String> get _tokens => MathRecognizer._tokens!;

  List<List<InkPoint>>? _ink;
  var _encoded = <String, OrtValue>{};

  Future<void> dispose() async {
    _ink = null;
    final encoded = _encoded;
    _encoded = {};
    await MathRecognizer._disposeAll(encoded);
  }

  /// Returns false if there's no ink.
  Future<bool> _look(List<List<InkPoint>> strokes) async {
    if (identical(_ink, strokes)) return true;
    await dispose();
    final features = await _featuresOf(strokes);
    if (features == null) return false;
    final n = features.chunkCount;
    List<bool> toBools(Uint8List mask) => [for (final m in mask) m == 1];

    final inputs = <String, OrtValue>{};
    try {
      Future<void> add(String name, dynamic data, List<int> shape) async =>
          inputs[name] = await OrtValue.fromList(data, shape);
      await add('images', features.image, [1, 2, 192, features.imageBucket]);
      await add('image_widths', Int64List.fromList([features.imageWidth]), [1]);
      await add('chunk_points', features.chunkPoints, [1, n, 8, 20]);
      await add('chunk_point_mask', toBools(features.chunkPointMask), [
        1,
        n,
        8,
      ]);
      await add('chunk_meta', features.chunkMeta, [1, n, 10]);
      await add('chunk_mask', toBools(features.chunkMask), [1, n]);
      await add('writer_style', Float32List(_styleDim), [1, _styleDim]);
      _encoded = await MathRecognizer._encoder!.run(inputs);
      await _encoded.remove('memory')?.dispose();
      _ink = strokes;
      return true;
    } finally {
      await MathRecognizer._disposeAll(inputs);
    }
  }

  static Future<InkFeatures?> _featuresOf(List<List<InkPoint>> strokes) =>
      Isolate.run(() => InkFeatures.from(strokes));

  static Future<Map<String, OrtValue>> _emptyCache() async => {
    for (int layer = 0; layer < _layers; layer++)
      for (final name in ['past_k_$layer', 'past_v_$layer'])
        name: await OrtValue.fromList(Float32List(0), [
          1,
          _heads,
          0,
          _headDim,
        ]),
  };

  /// Returns the scores of every possible next token, for each of [ids].
  Future<(List<dynamic>, Map<String, OrtValue>)> _step(
    List<int> ids,
    int position,
    Map<String, OrtValue> cache,
  ) async {
    final tokenIds = await OrtValue.fromList(Int64List.fromList(ids), [
      1,
      ids.length,
    ]);
    final positionValue = await OrtValue.fromList(
      Int64List.fromList([position]),
      [1],
    );
    try {
      final outputs = await MathRecognizer._decoder!.run({
        'token_ids': tokenIds,
        'position': positionValue,
        ...cache,
        ..._encoded,
      });
      final logitsValue = outputs.remove('logits')!;
      final logits = await logitsValue.asFlattenedList();
      await logitsValue.dispose();
      return (
        logits,
        {
          for (final MapEntry(:key, :value) in outputs.entries)
            key.replaceFirst('new_', 'past_'): value,
        },
      );
    } finally {
      await tokenIds.dispose();
      await positionValue.dispose();
    }
  }

  @override
  Future<List<String>> read(List<List<InkPoint>> strokes) =>
      _readFrom(strokes, _forwards);

  @override
  Future<List<String>> readBackwards(List<List<InkPoint>> strokes) async {
    final tokens = await _readFrom(strokes, _backwards);
    return tokens.reversed.toList();
  }

  Future<List<String>> _readFrom(
    List<List<InkPoint>> strokes,
    int start,
  ) async {
    if (!await _look(strokes)) return [];
    final bannedIds = {for (final token in banned) _tokens.indexOf(token)};
    var cache = await _emptyCache();
    try {
      final result = <String>[];
      int token = start;
      for (int position = 0; position < _maxTokens - 1; position++) {
        final (logits, newCache) = await _step([token], position, cache);
        await MathRecognizer._disposeAll(cache);
        cache = newCache;

        token = 0;
        for (int i = 1; i < logits.length; i++) {
          if (bannedIds.contains(i)) continue;
          if ((logits[i] as num) > (logits[token] as num)) token = i;
        }
        if (token == _end) break;
        if (token >= _specialTokens) result.add(_tokens[token]);
      }
      return result;
    } finally {
      await MathRecognizer._disposeAll(cache);
    }
  }

  @override
  Future<double> score(
    List<List<InkPoint>> strokes,
    List<String> tokens,
  ) async {
    if (!await _look(strokes)) return double.negativeInfinity;
    final ids = [for (final token in tokens) _tokens.indexOf(token)];
    return await _scoreFrom(_forwards, ids) +
        await _scoreFrom(_backwards, ids.reversed.toList());
  }

  /// The log-probability of reading exactly [ids].
  Future<double> _scoreFrom(int start, List<int> ids) async {
    final cache = await _emptyCache();
    var newCache = <String, OrtValue>{};
    try {
      final List<dynamic> logits;
      (logits, newCache) = await _step([start, ...ids], 0, cache);
      final vocabulary = _tokens.length;
      final expected = [...ids, _end];
      double total = 0;
      for (int i = 0; i < expected.length; i++) {
        final row = i * vocabulary;
        double highest = double.negativeInfinity;
        for (int t = 0; t < vocabulary; t++) {
          highest = max(highest, (logits[row + t] as num).toDouble());
        }
        double sum = 0;
        for (int t = 0; t < vocabulary; t++) {
          sum += exp((logits[row + t] as num) - highest);
        }
        total += (logits[row + expected[i]] as num) - highest - log(sum);
      }
      return total;
    } finally {
      await MathRecognizer._disposeAll(cache);
      await MathRecognizer._disposeAll(newCache);
    }
  }
}
