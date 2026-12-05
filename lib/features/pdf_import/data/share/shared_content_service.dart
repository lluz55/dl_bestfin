import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:bestfin/features/pdf_import/domain/models/shared_file.dart';

/// Canal nativo implementado na `MainActivity` (Android).
///
/// Contrato:
/// - `getInitialSharedFiles` → `List<Map<String, String>>` com `path` e
///   `mimeType`. Devolve os arquivos recebidos antes do app abrir e limpa os
///   pendentes no lado nativo.
/// - `onSharedFiles` (nativo → Dart) → mesma lista, quando o app já está
///   aberto e recebe um novo compartilhamento (`onNewIntent`).
const String sharedIntakeChannelName = 'bestfin/share_intake';

/// Entrega de arquivos compartilhados de outros apps para o BestFin.
abstract class SharedContentService {
  /// Arquivos recebidos enquanto o app estava fechado. Só deve ser chamado uma
  /// vez por execução: o lado nativo limpa a fila ao responder.
  Future<List<SharedFile>> takeInitialFiles();

  /// Novos arquivos recebidos com o app já aberto.
  Stream<List<SharedFile>> get incomingFiles;

  Future<void> dispose();
}

/// Implementação usada fora do Android: o compartilhamento para o app só
/// existe na plataforma Android nesta tarefa.
class UnsupportedSharedContentService implements SharedContentService {
  const UnsupportedSharedContentService();

  @override
  Future<List<SharedFile>> takeInitialFiles() async => const <SharedFile>[];

  @override
  Stream<List<SharedFile>> get incomingFiles =>
      const Stream<List<SharedFile>>.empty();

  @override
  Future<void> dispose() async {}
}

/// Implementação Android: única classe que fala com o canal nativo.
class AndroidSharedContentService implements SharedContentService {
  AndroidSharedContentService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(sharedIntakeChannelName) {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  /// Mesmo limite aplicado na `MainActivity`.
  static const int maxFiles = 10;

  final MethodChannel _channel;
  final StreamController<List<SharedFile>> _controller =
      StreamController<List<SharedFile>>.broadcast();
  bool _disposed = false;

  @override
  Stream<List<SharedFile>> get incomingFiles => _controller.stream;

  @override
  Future<List<SharedFile>> takeInitialFiles() async {
    if (_disposed) return const <SharedFile>[];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>(
        'getInitialSharedFiles',
      );
      return parseSharedFiles(raw);
    } on PlatformException {
      return const <SharedFile>[];
    } on MissingPluginException {
      return const <SharedFile>[];
    }
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    if (call.method != 'onSharedFiles') return null;
    final files = parseSharedFiles(call.arguments);
    if (files.isNotEmpty && !_controller.isClosed) {
      _controller.add(files);
    }
    return null;
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _channel.setMethodCallHandler(null);
    await _controller.close();
  }
}

/// Valida e converte a resposta do canal nativo.
///
/// Entradas inválidas (sem caminho absoluto, mimeType não suportado, campos
/// ausentes) são descartadas silenciosamente.
List<SharedFile> parseSharedFiles(Object? raw) {
  if (raw is! List) return const <SharedFile>[];
  final files = <SharedFile>[];
  for (final entry in raw) {
    if (entry is! Map) continue;
    final path = entry['path'];
    final mimeType = entry['mimeType'];
    if (path is! String || mimeType is! String) continue;
    if (path.trim().isEmpty || !path.startsWith('/')) continue;
    final file = SharedFile(path: path, mimeType: mimeType.trim());
    if (!file.isSupported) continue;
    files.add(file);
    if (files.length >= AndroidSharedContentService.maxFiles) break;
  }
  return List<SharedFile>.unmodifiable(files);
}

/// Apaga os temporários copiados do compartilhamento.
///
/// Nunca lança: uma falha de remoção não deve interromper a importação.
Future<void> deleteSharedFiles(Iterable<String> paths) async {
  for (final path in paths) {
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Melhor esforço: o cache do app é limpo pelo sistema.
    }
  }
}
