import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/core/router/app_router.dart';
import 'package:bestfin/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:bestfin/features/pdf_import/data/share/shared_content_service.dart';
import 'package:bestfin/features/pdf_import/domain/models/shared_file.dart';
import 'package:bestfin/features/pdf_import/domain/services/shared_intake_policy.dart';
import 'package:bestfin/features/security/presentation/providers/security_provider.dart';

/// Aviso em pt-BR mostrado quando o app está em onboarding e o conteúdo
/// compartilhado é descartado.
const String kSharedIntakeOnboardingMessage =
    'Conclua a configuração do BestFin para importar comprovantes '
    'compartilhados.';

/// Entrega de arquivos compartilhados. Fora do Android vira no-op — testes
/// sobrescrevem com um fake.
final sharedContentServiceProvider = Provider<SharedContentService>((ref) {
  if (Platform.isAndroid) {
    final service = AndroidSharedContentService();
    ref.onDispose(() {
      unawaited(service.dispose());
    });
    return service;
  }
  return const UnsupportedSharedContentService();
});

/// Abre o fluxo de importação com os arquivos recebidos.
typedef SharedIntakeNavigator = void Function(List<SharedFile> files);

/// Apaga os temporários de um lote descartado.
typedef SharedIntakeDiscarder = Future<void> Function(List<SharedFile> files);

/// Navegação usada pelo intake. Testes sobrescrevem para só observar.
final sharedIntakeNavigatorProvider = Provider<SharedIntakeNavigator>((ref) {
  return (files) {
    unawaited(
      ref
          .read(appRouterProvider)
          .push('/pdf-import', extra: SharedImportRequest(files: files)),
    );
  };
});

final sharedIntakeDiscarderProvider = Provider<SharedIntakeDiscarder>((ref) {
  return (files) => deleteSharedFiles([for (final file in files) file.path]);
});

/// Aviso exibido acima do app (o banner global em `main.dart`).
class SharedIntakeNotice {
  const SharedIntakeNotice({required this.message, required this.sequence});

  final String message;
  final int sequence;
}

class SharedIntakeNoticeNotifier extends Notifier<SharedIntakeNotice?> {
  int _sequence = 0;

  @override
  SharedIntakeNotice? build() => null;

  /// Cada chamada gera uma instância nova para o listener reagir mesmo quando
  /// a mensagem é a mesma.
  void notify(String message) {
    _sequence++;
    state = SharedIntakeNotice(message: message, sequence: _sequence);
  }
}

final sharedIntakeNoticeProvider =
    NotifierProvider<SharedIntakeNoticeNotifier, SharedIntakeNotice?>(
      SharedIntakeNoticeNotifier.new,
    );

/// Recebe os arquivos compartilhados e decide quando/como abrir a importação.
///
/// - onboarding incompleto → descarta e apaga os temporários;
/// - app bloqueado (PIN/biometria) → guarda e aguarda o desbloqueio;
/// - liberado → navega para `/pdf-import` com os arquivos.
///
/// Os temporários são apagados pelo fluxo de importação ao terminar; nada é
/// registrado em log.
class SharedIntakeNotifier extends Notifier<List<SharedFile>> {
  StreamSubscription<List<SharedFile>>? _subscription;
  bool _processing = false;
  bool _pendingProcess = false;

  @override
  List<SharedFile> build() {
    ref.listen<bool>(isLockedProvider, (_, _) {
      unawaited(_process());
    });
    ref.listen<bool>(biometricsEnabledProvider, (_, _) {
      unawaited(_process());
    });
    ref.listen<bool>(onboardingCompletedProvider, (_, _) {
      unawaited(_process());
    });
    ref.onDispose(() {
      unawaited(_subscription?.cancel());
    });
    return const <SharedFile>[];
  }

  /// Começa a escutar o canal nativo. Idempotente.
  Future<void> start() async {
    if (_subscription != null) return;
    final service = ref.read(sharedContentServiceProvider);
    // Assina antes de pedir os iniciais para não perder um `onNewIntent`
    // concorrente.
    _subscription = service.incomingFiles.listen((files) {
      if (files.isEmpty) return;
      unawaited(handleIncoming(files));
    });
    final initial = await service.takeInitialFiles();
    if (initial.isNotEmpty) await handleIncoming(initial);
  }

  /// Enfileira um lote recebido (inicial ou com o app aberto).
  Future<void> handleIncoming(List<SharedFile> files) async {
    final supported = [
      for (final file in files)
        if (file.isSupported) file,
    ];
    if (supported.isEmpty) return;

    final merged = <SharedFile>[...state];
    for (final file in supported) {
      if (merged.length >= AndroidSharedContentService.maxFiles) break;
      if (merged.any((existing) => existing.path == file.path)) continue;
      merged.add(file);
    }
    state = List<SharedFile>.unmodifiable(merged);
    await _process();
  }

  bool get _locked =>
      ref.read(isLockedProvider) && ref.read(biometricsEnabledProvider);

  Future<void> _process() async {
    if (_processing) {
      // Um lote chegou (ou o estado mudou) durante o processamento atual:
      // reprocessa ao final para não deixar arquivos presos na fila.
      _pendingProcess = true;
      return;
    }
    final files = state;
    if (files.isEmpty) return;

    _processing = true;
    try {
      final decision = SharedIntakeDecision.evaluate(
        files: files,
        onboardingCompleted: ref.read(onboardingCompletedProvider),
        locked: _locked,
      );
      switch (decision.action) {
        case SharedIntakeAction.none:
          return;
        case SharedIntakeAction.discard:
          state = const <SharedFile>[];
          await ref.read(sharedIntakeDiscarderProvider)(files);
          if (!ref.read(onboardingCompletedProvider)) {
            ref
                .read(sharedIntakeNoticeProvider.notifier)
                .notify(kSharedIntakeOnboardingMessage);
          }
        case SharedIntakeAction.waitForUnlock:
          return;
        case SharedIntakeAction.navigate:
          state = const <SharedFile>[];
          ref.read(sharedIntakeNavigatorProvider)(files);
      }
    } finally {
      _processing = false;
      if (_pendingProcess) {
        _pendingProcess = false;
        unawaited(_process());
      }
    }
  }
}

final sharedIntakeProvider =
    NotifierProvider<SharedIntakeNotifier, List<SharedFile>>(
      SharedIntakeNotifier.new,
    );
