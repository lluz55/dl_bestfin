import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/receipt_extractor.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';
import 'package:bestfin/features/pdf_import/domain/usecases/import_image_usecase.dart';
import 'package:flutter_test/flutter_test.dart';

final _clock = DateTime(2024, 3, 15, 12);

/// Motor fake: devolve o documento configurado por caminho ou lança o erro
/// configurado.
class _FakeTextRecognizer implements TextRecognizer {
  _FakeTextRecognizer(this._documents, {this.error});

  final Map<String, RecognizedDocument> _documents;
  final Object? error;

  @override
  bool get isAvailable => true;

  @override
  Future<RecognizedDocument> recognizeFile(String path) async {
    final error = this.error;
    if (error != null) throw error;
    final document = _documents[path];
    if (document == null) {
      throw const OcrException('Caminho não configurado no fake.');
    }
    return document;
  }

  @override
  Future<void> dispose() async {}
}

RecognizedDocument _doc(List<String> texts) {
  var top = 0.0;
  final lines = <RecognizedLine>[];
  for (final text in texts) {
    lines.add(
      RecognizedLine(text: text, top: top, left: 0, width: 400, height: 20),
    );
    top += 24;
  }
  return RecognizedDocument(lines: lines);
}

RecognizedDocument _receipt({String amount = r'R$ 1.234,56'}) {
  return _doc([
    'Comprovante de transferência',
    'Pix enviado',
    'Valor $amount',
    'Data 10/03/2024',
    'Favorecido João da Silva',
  ]);
}

ImportImageUseCase _useCase(TextRecognizer recognizer) {
  return ImportImageUseCase(
    recognizer: recognizer,
    extractor: ReceiptExtractor(clock: () => _clock),
  );
}

void main() {
  group('ImportImageUseCase', () {
    test('extrai a transação de uma imagem com comprovante', () async {
      final useCase = _useCase(
        _FakeTextRecognizer({'/tmp/receipt.png': _receipt()}),
      );

      final result = await useCase(['/tmp/receipt.png']);

      expect(result.failureCount, 0);
      expect(result.totalCount, 1);
      expect(result.hasFailures, isFalse);
      expect(result.warningMessage, isNull);

      final transaction = result.transactions.single;
      expect(transaction.amountCents, 123456);
      expect(transaction.origin, ImportOrigin.ocr);
      expect(transaction.date, DateTime(2024, 3, 10));
    });

    test('imagem sem texto reconhecível não gera transação', () async {
      final useCase = _useCase(
        _FakeTextRecognizer({
          '/tmp/empty.png': _doc(['   ', '']),
        }),
      );

      final result = await useCase(['/tmp/empty.png']);

      expect(result.transactions, isEmpty);
      expect(result.failureCount, 1);
      expect(result.failures.single.reason, ImportImageFailureReason.noText);
      expect(
        result.failures.single.message,
        'Não encontrei texto nesta imagem. Tente uma foto mais nítida, '
        'sem cortes e com boa luz.',
      );
    });

    test('texto sem valor nem data pede confirmação do comprovante', () async {
      final useCase = _useCase(
        _FakeTextRecognizer({
          '/tmp/text.png': _doc(['Olá, tudo bem?', 'Até logo.']),
        }),
      );

      final result = await useCase(['/tmp/text.png']);

      expect(result.transactions, isEmpty);
      expect(
        result.failures.single.reason,
        ImportImageFailureReason.notAReceipt,
      );
      expect(
        result.failures.single.message,
        'Li o texto, mas não encontrei valor nem data. Confira se é um '
        'comprovante.',
      );
    });

    test('falha do motor vira mensagem genérica', () async {
      final useCase = _useCase(
        _FakeTextRecognizer(
          const {},
          error: const OcrException('boom interno'),
        ),
      );

      final result = await useCase(['/tmp/broken.png']);

      expect(result.transactions, isEmpty);
      expect(
        result.failures.single.reason,
        ImportImageFailureReason.engineFailure,
      );
      expect(
        result.failures.single.message,
        'Falha ao reconhecer o texto. Tente novamente.',
      );
      expect(result.failures.single.message, isNot(contains('boom')));
    });

    test('uma imagem com falha não derruba as demais', () async {
      final recognizer = _FakeTextRecognizer({
        '/tmp/a.png': _receipt(amount: r'R$ 10,00'),
        '/tmp/c.png': _receipt(amount: r'R$ 30,00'),
      });
      final useCase = _useCase(recognizer);

      final result = await useCase(['/tmp/a.png', '/tmp/b.png', '/tmp/c.png']);

      expect(result.transactionCount, 2);
      expect(result.failureCount, 1);
      expect(result.totalCount, 3);
      expect(result.warningMessage, '1 de 3 imagens não foi reconhecida');
      expect(result.transactions.map((t) => t.amountCents), [1000, 3000]);
      expect(result.failures.single.path, '/tmp/b.png');
    });

    test('lista vazia devolve resultado vazio', () async {
      final useCase = _useCase(_FakeTextRecognizer(const {}));

      final result = await useCase(const []);

      expect(result.transactions, isEmpty);
      expect(result.failures, isEmpty);
      expect(result.warningMessage, isNull);
    });
  });
}
