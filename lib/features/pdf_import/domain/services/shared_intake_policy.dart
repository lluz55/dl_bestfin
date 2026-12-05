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

/// Para onde um lote liberado é encaminhado.
enum SharedIntakeTarget {
  /// Importação de PDF/comprovante (`/pdf-import`).
  receipts,

  /// Importação de extrato OFX/CSV (`/bank-import`), que lê um arquivo por
  /// vez.
  statement,
}

/// Divisão de um lote liberado entre os fluxos de importação.
///
/// PDFs e imagens têm prioridade: se o lote tem algum, ele vai para a
/// importação de comprovantes e os extratos do mesmo lote são descartados
/// (misturar os dois fluxos num único compartilhamento não é suportado).
/// Só com extratos, o primeiro abre a importação de extrato e os demais são
/// descartados. Os descartados devem ter os temporários apagados.
class SharedIntakeRoute {
  const SharedIntakeRoute({
    required this.target,
    required this.files,
    required this.discarded,
  });

  final SharedIntakeTarget target;
  final List<SharedFile> files;
  final List<SharedFile> discarded;

  static SharedIntakeRoute of(List<SharedFile> files) {
    final receipts = [
      for (final file in files)
        if (!file.isStatement) file,
    ];
    final statements = [
      for (final file in files)
        if (file.isStatement) file,
    ];
    if (receipts.isNotEmpty || statements.isEmpty) {
      return SharedIntakeRoute(
        target: SharedIntakeTarget.receipts,
        files: receipts,
        discarded: statements,
      );
    }
    return SharedIntakeRoute(
      target: SharedIntakeTarget.statement,
      files: [statements.first],
      discarded: statements.sublist(1),
    );
  }
}
