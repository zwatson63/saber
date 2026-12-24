import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

/// Why the model couldn't be downloaded, with a message for the user.
class ModelDownloadException implements Exception {
  const new(this.message);
  final String message;

  static const offline = ModelDownloadException(
    "Couldn't download it. Check your internet connection and try again.",
  );
  static const changed = ModelDownloadException(
    'The model file online has changed, so this version of the app '
    "can't use it. It isn't a problem with your internet. "
    'Please check for a newer version of the app.',
  );
  static const noSpace = ModelDownloadException(
    "There isn't enough free storage. Free up about 300 MB and try again.",
  );
  static const notSaved = ModelDownloadException(
    "It downloaded, but couldn't be saved on this device.",
  );

  @override
  String toString() => message;
}

/// Downloads a zip file, checks that it's one we've tested, and unpacks it.
class ModelDownloader {
  new({
    required this.sources,
    required this.approved,
    required this.folderName,
    http.Client Function()? createClient,
  }) : _createClient = createClient ?? http.Client.new;

  static final log = Logger('ModelDownloader');

  /// Where to download from. Later ones are only used if earlier ones fail.
  final List<Uri> sources;

  /// The size of each file that's been tested, by its SHA-256.
  final Map<String, int> approved;

  /// The folder inside the zip file.
  final String folderName;

  final http.Client Function() _createClient;

  /// Returns once `[parent]/[folderName]` is ready, or if it was cancelled.
  Future<void> download(
    Directory parent, {
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final zip = File('${parent.path}/model.zip');
    final unpacked = Directory('${parent.path}/unpacking');
    final client = _createClient();
    try {
      await parent.create(recursive: true);
      ModelDownloadException? problem;
      for (final source in sources) {
        try {
          final isComplete = await _fetch(
            client,
            source,
            zip,
            onProgress,
            isCancelled,
          );
          if (!isComplete) return;
          problem = null;
          break;
        } on ModelDownloadException catch (e) {
          log.warning('Could not use $source: $e');
          // A changed file explains more than a missing backup
          if (problem != ModelDownloadException.changed) problem = e;
        }
      }
      if (problem != null) throw problem;

      if (await unpacked.exists()) await unpacked.delete(recursive: true);
      await _unpack(zip.path, unpacked.path);
      // Only a complete model ever gets its final name.
      await Directory(
        '${unpacked.path}/$folderName',
      ).rename('${parent.path}/$folderName');
    } on FileSystemException catch (e, st) {
      log.severe('Could not save the model', e, st);
      const noSpaceLeft = 28;
      throw e.osError?.errorCode == noSpaceLeft
          ? ModelDownloadException.noSpace
          : ModelDownloadException.notSaved;
    } finally {
      client.close();
      try {
        if (await zip.exists()) await zip.delete();
        if (await unpacked.exists()) await unpacked.delete(recursive: true);
      } on FileSystemException catch (e) {
        log.warning('Could not clean up: $e');
      }
    }
  }

  static Future<void> _unpack(String zip, String folder) =>
      Isolate.run(() => extractFileToDisk(zip, folder));

  /// Downloads an approved file. Returns false if it was cancelled.
  Future<bool> _fetch(
    http.Client client,
    Uri source,
    File zip,
    void Function(double progress)? onProgress,
    bool Function()? isCancelled,
  ) async {
    try {
      final response = await client.send(http.Request('GET', source));
      if (response.statusCode != 200) {
        log.warning('$source returned ${response.statusCode}');
        throw ModelDownloadException.offline;
      }
      final length = response.contentLength;
      // Don't download the whole file just to reject it
      if (length != null && !approved.containsValue(length)) {
        throw ModelDownloadException.changed;
      }

      final total = length ?? approved.values.reduce(max);
      final sink = zip.openWrite();
      int received = 0;
      try {
        await for (final bytes in response.stream) {
          if (isCancelled?.call() ?? false) return false;
          sink.add(bytes);
          received += bytes.length;
          onProgress?.call(min(received / total, 1));
        }
      } finally {
        await sink.close();
      }
      if (length != null && received < length) {
        throw ModelDownloadException.offline;
      }
    } on http.ClientException catch (e) {
      log.warning('Lost connection to $source: $e');
      throw ModelDownloadException.offline;
    } on SocketException catch (e) {
      log.warning('Lost connection to $source: $e');
      throw ModelDownloadException.offline;
    } on HandshakeException catch (e) {
      log.warning('No secure connection to $source: $e');
      throw ModelDownloadException.offline;
    }

    final digest = await sha256.bind(zip.openRead()).first;
    if (!approved.containsKey(digest.toString())) {
      throw ModelDownloadException.changed;
    }
    return true;
  }
}
