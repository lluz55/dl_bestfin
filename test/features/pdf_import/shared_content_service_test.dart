import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/features/pdf_import/data/share/shared_content_service.dart';
import 'package:bestfin/features/pdf_import/domain/models/shared_file.dart';

const _channel = MethodChannel(sharedIntakeChannelName);
const _codec = StandardMethodCodec();

TestDefaultBinaryMessenger get _messenger =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    _messenger.setMockMethodCallHandler(_channel, null);
  });

  group('AndroidSharedContentService', () {
    test('lê os arquivos iniciais e ignora entradas inválidas', () async {
      _messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method != 'getInitialSharedFiles') return null;
        return <Map<String, String>>[
          {'path': '/cache/shared_intake/a.png', 'mimeType': 'image/png'},
          {'path': '/cache/shared_intake/b.pdf', 'mimeType': 'application/pdf'},
          {'path': 'relativo.png', 'mimeType': 'image/png'},
          {'path': '/cache/shared_intake/c.txt', 'mimeType': 'text/plain'},
          {'path': '/cache/shared_intake/d.png'},
          {'path': '', 'mimeType': 'image/jpeg'},
        ];
      });

      final service = AndroidSharedContentService(channel: _channel);
      addTearDown(service.dispose);

      final files = await service.takeInitialFiles();

      expect(files, hasLength(2));
      expect(files.first.path, '/cache/shared_intake/a.png');
      expect(files.first.isImage, isTrue);
      expect(files.last.mimeType, 'application/pdf');
      expect(files.last.isPdf, isTrue);
    });

    test('limita o lote a 10 arquivos', () async {
      _messenger.setMockMethodCallHandler(_channel, (call) async {
        return <Map<String, String>>[
          for (var i = 0; i < 25; i++)
            {'path': '/cache/shared_intake/$i.png', 'mimeType': 'image/png'},
        ];
      });

      final service = AndroidSharedContentService(channel: _channel);
      addTearDown(service.dispose);

      final files = await service.takeInitialFiles();

      expect(files, hasLength(AndroidSharedContentService.maxFiles));
    });

    test('falha do canal devolve lista vazia', () async {
      _messenger.setMockMethodCallHandler(
        _channel,
        (call) async => throw PlatformException(code: 'error'),
      );

      final service = AndroidSharedContentService(channel: _channel);
      addTearDown(service.dispose);

      expect(await service.takeInitialFiles(), isEmpty);
    });

    test('evento nativo onSharedFiles chega em incomingFiles', () async {
      final service = AndroidSharedContentService(channel: _channel);
      addTearDown(service.dispose);

      final received = service.incomingFiles.first;
      await _messenger.handlePlatformMessage(
        sharedIntakeChannelName,
        _codec.encodeMethodCall(
          const MethodCall('onSharedFiles', <Map<String, String>>[
            {'path': '/cache/shared_intake/novo.jpg', 'mimeType': 'image/jpeg'},
          ]),
        ),
        null,
      );

      final files = await received;
      expect(files, hasLength(1));
      expect(files.single.path, '/cache/shared_intake/novo.jpg');
      expect(files.single.mimeType, 'image/jpeg');
    });

    test('evento nativo sem mimeType suportado é ignorado', () async {
      final service = AndroidSharedContentService(channel: _channel);
      addTearDown(service.dispose);

      var emitted = false;
      final subscription = service.incomingFiles.listen((_) => emitted = true);
      addTearDown(subscription.cancel);

      await _messenger.handlePlatformMessage(
        sharedIntakeChannelName,
        _codec.encodeMethodCall(
          const MethodCall('onSharedFiles', <Map<String, String>>[
            {'path': '/cache/shared_intake/x.txt', 'mimeType': 'text/plain'},
          ]),
        ),
        null,
      );
      await pumpEventQueue();

      expect(emitted, isFalse);
    });
  });

  group('UnsupportedSharedContentService', () {
    test('é no-op: sem iniciais e sem eventos', () async {
      const service = UnsupportedSharedContentService();

      expect(await service.takeInitialFiles(), isEmpty);
      await expectLater(service.incomingFiles, emitsDone);
      await service.dispose();
    });
  });

  group('parseSharedFiles', () {
    test('aceita imagem, PDF e extratos normalizados e rejeita o resto', () {
      final files = parseSharedFiles(<Object?>[
        {'path': '/a.png', 'mimeType': 'image/png'},
        {'path': '/b.pdf', 'mimeType': 'application/pdf'},
        {'path': '/d.ofx', 'mimeType': kSharedOfxMimeType},
        {'path': '/e.csv', 'mimeType': kSharedCsvMimeType},
        {'path': '/f.txt', 'mimeType': 'text/plain'},
        {'path': '/c.pdf', 'mimeType': 'application/zip'},
        {'path': 42, 'mimeType': 'image/png'},
        'não é mapa',
        null,
      ]);

      expect(files.map((file) => file.path), [
        '/a.png',
        '/b.pdf',
        '/d.ofx',
        '/e.csv',
      ]);
      expect(files.where((file) => file.isStatement), hasLength(2));
    });

    test('resposta que não é lista devolve vazio', () {
      expect(parseSharedFiles(null), isEmpty);
      expect(parseSharedFiles('x'), isEmpty);
    });
  });

  group('deleteSharedFiles', () {
    test('apaga os temporários e ignora caminhos inexistentes', () async {
      final directory = await Directory.systemTemp.createTemp('bestfin_share');
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/a.png');
      await file.writeAsBytes(const [1, 2, 3]);

      await deleteSharedFiles([file.path, '${directory.path}/nao_existe.png']);

      expect(await file.exists(), isFalse);
    });
  });

  test('SharedImportRequest separa PDFs de imagens', () {
    const request = SharedImportRequest(
      files: [
        SharedFile(path: '/a.pdf', mimeType: 'application/pdf'),
        SharedFile(path: '/b.jpg', mimeType: 'image/jpeg'),
        SharedFile(path: '/c.png', mimeType: 'image/png'),
      ],
    );

    expect(request.pdfPaths, ['/a.pdf']);
    expect(request.imagePaths, ['/b.jpg', '/c.png']);
    expect(request.allPaths, ['/a.pdf', '/b.jpg', '/c.png']);
  });
}
