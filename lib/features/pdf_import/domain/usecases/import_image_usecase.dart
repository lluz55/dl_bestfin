import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/receipt_extractor.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';
import 'package:flutter/foundation.dart';

/// Motivo pelo qual uma imagem não gerou transação.
enum ImportImageFailureReason {
  /// O motor não encontrou nenhum texto na imagem.
  noText,

  /// Havia texto, mas sem valor nem data reconhecíveis.
  notAReceipt,

  /// O motor de OCR falhou.
  engineFailure,
}

/// Uma imagem que não pôde ser convertida em transação.
class ImportImageFailure {
  const ImportImageFailure({required this.path, required this.reason});

  final String path;
  final ImportImageFailureReason reason;

  /// Mensagem pronta para a UI (pt-BR, sem stack trace).
  String get message {
    switch (reason) {
      case ImportImageFailureReason.noText:
        return 'Não encontrei texto nesta imagem. Tente uma foto mais nítida, '
            'sem cortes e com boa luz.';
      case ImportImageFailureReason.notAReceipt:
        return 'Li o texto, mas não encontrei valor nem data. Confira se é um '
            'comprovante.';
      case ImportImageFailureReason.engineFailure:
        return 'Falha ao reconhecer o texto. Tente novamente.';
    }
  }
}

/// Resultado da importação de uma ou várias imagens.
class ImportImageResult {
  const ImportImageResult({required this.transactions, required this.failures});

  /// Transações extraídas, na ordem das imagens informadas.
  final List<PdfParsedTransaction> transactions;

  /// Imagens que falharam, na ordem das imagens informadas.
  final List<ImportImageFailure> failures;

  int get transactionCount => transactions.length;

  int get failureCount => failures.length;

  /// Total de imagens processadas (sucessos + falhas).
  int get totalCount => transactions.length + failures.length;

  bool get hasFailures => failures.isNotEmpty;

  /// Aviso da revisão, ex.: "1 de 3 imagens não foi reconhecida".
  /// `null` quando todas as imagens foram reconhecidas.
  String? get warningMessage {
    if (failures.isEmpty) return null;
    final verb = failureCount == 1
        ? 'não foi reconhecida'
        : 'não foram reconhecidas';
    return '$failureCount de $totalCount imagens $verb';
  }
}

/// Converte imagens de comprovante em transações.
///
/// Cada imagem é processada de forma independente: uma falha vira um
/// [ImportImageFailure] e não derruba as demais. O conteúdo reconhecido nunca
/// é logado.
class ImportImageUseCase {
  const ImportImageUseCase({
    required TextRecognizer recognizer,
    ReceiptExtractor extractor = const ReceiptExtractor(),
  }) : _recognizer = recognizer,
       _extractor = extractor;

  final TextRecognizer _recognizer;
  final ReceiptExtractor _extractor;

  Future<ImportImageResult> call(List<String> paths) async {
    final transactions = <PdfParsedTransaction>[];
    final failures = <ImportImageFailure>[];

    for (final path in paths) {
      final failure = await _process(path, transactions);
      if (failure != null) failures.add(failure);
    }

    return ImportImageResult(transactions: transactions, failures: failures);
  }

  /// Processa uma imagem; devolve a falha ou `null` em caso de sucesso.
  Future<ImportImageFailure?> _process(
    String path,
    List<PdfParsedTransaction> transactions,
  ) async {
    final RecognizedDocument document;
    try {
      document = await _recognizer.recognizeFile(path);
    } catch (error) {
      // Só o tipo/descrição do erro, nunca o conteúdo do comprovante.
      debugPrint('OCR falhou ao reconhecer a imagem: $error');
      return ImportImageFailure(
        path: path,
        reason: ImportImageFailureReason.engineFailure,
      );
    }

    final hasText = document.lines.any((line) => line.text.trim().isNotEmpty);
    if (!hasText) {
      return ImportImageFailure(
        path: path,
        reason: ImportImageFailureReason.noText,
      );
    }

    final transaction = _extractor.extract(document);
    if (transaction == null) {
      return ImportImageFailure(
        path: path,
        reason: ImportImageFailureReason.notAReceipt,
      );
    }

    transactions.add(transaction);
    return null;
  }
}
