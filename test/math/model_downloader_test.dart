import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:saber/math/model_downloader.dart';

void main() {
  List<int> makeZip(String text) => ZipEncoder().encode(
    Archive()..addFile(ArchiveFile.string('model/manifest.json', text)),
  );

  final good = makeZip('the model that was tested');
  final changed = makeZip('a different model, with a different length');
  final first = Uri.parse('https://example.com/first.zip');
  final second = Uri.parse('https://example.com/second.zip');

  late Directory folder;
  late List<Uri> requested;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('model_downloader_test');
    addTearDown(() => folder.deleteSync(recursive: true));
    requested = [];
  });

  Future<void> download(
    Map<Uri, http.Response> responses, {
    void Function(double)? onProgress,
    bool Function()? isCancelled,
  }) => ModelDownloader(
    sources: [first, second],
    approved: {sha256.convert(good).toString(): good.length},
    folderName: 'model',
    createClient: () => MockClient((request) async {
      requested.add(request.url);
      return responses[request.url] ??
          (throw http.ClientException('No connection'));
    }),
  ).download(folder, onProgress: onProgress, isCancelled: isCancelled);

  Matcher throwsProblem(ModelDownloadException problem) => throwsA(problem);

  File manifest() => File('${folder.path}/model/manifest.json');
  void expectNothingLeft() => expect(folder.listSync(), isEmpty);

  test('Downloads and unpacks from the first source', () async {
    final progress = <double>[];
    await download({
      first: http.Response.bytes(good, 200),
    }, onProgress: progress.add);
    expect(manifest().readAsStringSync(), 'the model that was tested');
    expect(folder.listSync(), hasLength(1), reason: 'The zip is deleted');
    expect(requested, [first]);
    expect(progress.last, 1);
  });

  test('Uses the second source if the first is missing or changed', () async {
    for (final broken in [
      http.Response('Not found', 404),
      http.Response.bytes(changed, 200),
    ]) {
      requested.clear();
      await download({
        first: broken,
        second: http.Response.bytes(good, 200),
      });
      expect(manifest().existsSync(), isTrue);
      expect(requested, [first, second]);
      Directory('${folder.path}/model').deleteSync(recursive: true);
    }
  });

  test('A replaced file is never installed, and says so', () async {
    final sameLength = List.of(good)..[good.length ~/ 2] ^= 1;
    for (final file in [changed, sameLength]) {
      await expectLater(
        download({
          first: http.Response('Not found', 404),
          second: http.Response.bytes(file, 200),
        }),
        throwsProblem(ModelDownloadException.changed),
      );
      expectNothingLeft();
    }
  });

  test('Only blames the internet when it is the internet', () async {
    await expectLater(
      download({}),
      throwsProblem(ModelDownloadException.offline),
    );
    expectNothingLeft();
  });

  test('Cancelling leaves nothing behind', () async {
    await download({
      first: http.Response.bytes(good, 200),
    }, isCancelled: () => true);
    expectNothingLeft();
  });
}
