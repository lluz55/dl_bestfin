import 'package:bestfin/features/pdf_import/domain/models/shared_file.dart';

/// O que fazer com um lote de arquivos compartilhados.
enum SharedIntakeAction {
  /// Nada a fazer (lote vazio).
  none,

  /// Descartar o conteúdo e apagar os temporários (app em onboarding).
  discard,

  /// Guardar e aguardar o desbloqueio do app (PIN/biometria ativo).
  waitForUnlock,

  /// Abrir o fluxo de importação já com os arquivos.
  navigate,
}

/// Decisão do app ao receber arquivos compartilhados.
///
/// Regra (task 82, §8.3): com o onboarding incompleto o conteúdo é descartado;
/// com o app bloqueado o conteúdo aguarda; liberado, navega para a importação.
class SharedIntakeDecision {
  const SharedIntakeDecision({
    required this.action,
    this.files = const <SharedFile>[],
  });

  final SharedIntakeAction action;
  final List<SharedFile> files;

  bool get shouldDiscard => action == SharedIntakeAction.discard;

  bool get shouldWait => action == SharedIntakeAction.waitForUnlock;

  bool get shouldNavigate => action == SharedIntakeAction.navigate;

  static SharedIntakeDecision evaluate({
    required List<SharedFile> files,
    required bool onboardingCompleted,
    required bool locked,
  }) {
    if (files.isEmpty) {
      return const SharedIntakeDecision(action: SharedIntakeAction.none);
    }
    if (!onboardingCompleted) {
      return SharedIntakeDecision(
        action: SharedIntakeAction.discard,
        files: files,
      );
    }
    if (locked) {
      return SharedIntakeDecision(
        action: SharedIntakeAction.waitForUnlock,
        files: files,
      );
    }
    return SharedIntakeDecision(
      action: SharedIntakeAction.navigate,
      files: files,
    );
  }
}
