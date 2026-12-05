import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/receipt_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

final _clock = DateTime(2024, 6, 1, 12);

ReceiptExtractor _extractor() => ReceiptExtractor(clock: () => _clock);

RecognizedDocument _doc(List<String> texts, {List<double>? heights}) {
  var top = 0.0;
  final lines = <RecognizedLine>[];
  for (var i = 0; i < texts.length; i++) {
    final height = heights == null ? 20.0 : heights[i];
    lines.add(
      RecognizedLine(
        text: texts[i],
        top: top,
        left: 0,
        width: 400,
        height: height,
      ),
    );
    top += height + 4;
  }
  return RecognizedDocument(lines: lines);
}

PdfParsedTransaction? _extract(List<String> texts, {List<double>? heights}) {
  return _extractor().extract(_doc(texts, heights: heights));
}

void _expectDate(DateTime? actual, DateTime expected) {
  expect(actual, isNotNull);
  expect(actual!.year, expected.year);
  expect(actual.month, expected.month);
  expect(actual.day, expected.day);
}

void main() {
  group('ReceiptExtractor — casos vazios', () {
    test('texto vazio retorna null', () {
      expect(_extractor().extract(const RecognizedDocument(lines: [])), isNull);
      expect(_extract(['   ', '']), isNull);
    });

    test('texto sem valor nem data retorna null', () {
      expect(_extract(['Comprovante de transferência', 'Obrigado']), isNull);
    });

    test('data inválida sozinha também retorna null', () {
      expect(_extract(['31/02/2024']), isNull);
    });

    test('data válida sem valor retorna transação com valor zero', () {
      final result = _extract(['10/03/2024'])!;
      expect(result.amountCents, 0);
      expect(result.lowConfidence, contains(ReceiptField.amount));
    });
  });

  group('ReceiptExtractor — valor', () {
    test('valor com rótulo', () {
      final result = _extract(['Valor: R\$ 1.234,56', '10/03/2024'])!;
      expect(result.amountCents, 123456);
      expect(result.lowConfidence, isNot(contains(ReceiptField.amount)));
    });

    test('valor sem rótulo mas com R\$', () {
      final result = _extract(['Comprovante', 'R\$ 50,00'])!;
      expect(result.amountCents, 5000);
    });

    test('número sem R\$ só vale com rótulo na mesma linha ou acima', () {
      expect(_extract(['Valor', '50,00', '10/03/2024'])!.amountCents, 5000);

      final semRotulo = _extract(['Comprovante', '50,00', '10/03/2024'])!;
      expect(semRotulo.amountCents, 0);
      expect(semRotulo.lowConfidence, contains(ReceiptField.amount));
    });

    test('ignora saldo e tarifa próximos', () {
      final result = _extract([
        'Saldo anterior: R\$ 5.000,00',
        'Valor R\$ 50,00',
        'Tarifa: R\$ 2,00',
        '10/03/2024',
      ])!;
      expect(result.amountCents, 5000);
    });

    test('normaliza RS e espaços dentro do número', () {
      expect(_extract(['RS 1.234,56', '10/03/2024'])!.amountCents, 123456);
      expect(_extract(['R\$ 1 .234, 56', '10/03/2024'])!.amountCents, 123456);
    });

    test('sem rótulo escolhe a maior altura de linha', () {
      final result = _extract(['R\$ 10,00', 'R\$ 99,00'], heights: [20, 30])!;
      expect(result.amountCents, 9900);
      expect(result.lowConfidence, isNot(contains(ReceiptField.amount)));
    });

    test('empate sem rótulo marca baixa confiança', () {
      final result = _extract(['R\$ 10,00', 'R\$ 99,00'])!;
      expect(result.amountCents, 1000);
      expect(result.lowConfidence, contains(ReceiptField.amount));
    });

    test('rótulos de valor com valores diferentes marcam baixa confiança', () {
      final result = _extract([
        'Valor: R\$ 10,00',
        'Total pago: R\$ 20,00',
        '10/03/2024',
      ])!;
      expect(result.amountCents, 1000);
      expect(result.lowConfidence, contains(ReceiptField.amount));
    });

    test('sem valor retorna zero, marca baixa confiança e fica desmarcado', () {
      final result = _extract(['Pix recebido', '10/03/2024'])!;
      expect(result.amountCents, 0);
      expect(result.lowConfidence, contains(ReceiptField.amount));
      expect(result.selected, isFalse);
    });
  });

  group('ReceiptExtractor — data e hora', () {
    test('formatos numéricos', () {
      final expected = DateTime(2024, 3, 10);
      for (final raw in [
        '10/03/2024',
        '10/03/24',
        '10-03-2024',
        '10.03.2024',
      ]) {
        final result = _extract(['R\$ 10,00', raw])!;
        _expectDate(result.date, expected);
        expect(result.lowConfidence, isNot(contains(ReceiptField.date)));
      }
    });

    test('formatos com mês por extenso ou abreviado', () {
      final expected = DateTime(2024, 3, 10);
      for (final raw in [
        '10 mar 2024',
        '10 de março de 2024',
        '10 de mar. de 2024',
        '10 MARÇO 2024',
      ]) {
        final result = _extract(['R\$ 10,00', raw])!;
        _expectDate(result.date, expected);
      }
    });

    test('captura hora na mesma linha ou na seguinte', () {
      final sameLine = _extract(['R\$ 10,00', '10/03/2024 14:32:05'])!;
      expect(sameLine.date.hour, 14);
      expect(sameLine.date.minute, 32);
      expect(sameLine.date.second, 5);

      final nextLine = _extract(['R\$ 10,00', '10/03/2024', '14h32'])!;
      expect(nextLine.date.hour, 14);
      expect(nextLine.date.minute, 32);
    });

    test('prefere data do pagamento e ignora vencimento', () {
      final result = _extract([
        'Vencimento: 20/03/2024',
        'Data do pagamento: 10/03/2024',
        'R\$ 10,00',
      ])!;
      _expectDate(result.date, DateTime(2024, 3, 10));
    });

    test('data inválida vira hoje com baixa confiança', () {
      final result = _extract(['R\$ 10,00', 'Data: 31/02/2024'])!;
      _expectDate(result.date, DateTime(2024, 6, 1));
      expect(result.lowConfidence, contains(ReceiptField.date));
    });

    test('data no futuro é rejeitada', () {
      final result = _extract(['R\$ 10,00', 'Data: 10/06/2024'])!;
      _expectDate(result.date, DateTime(2024, 6, 1));
      expect(result.lowConfidence, contains(ReceiptField.date));
    });

    test('sem data usa hoje e marca baixa confiança', () {
      final result = _extract(['R\$ 10,00'])!;
      _expectDate(result.date, DateTime(2024, 6, 1));
      expect(result.lowConfidence, contains(ReceiptField.date));
    });
  });

  group('ReceiptExtractor — tipo', () {
    test('detecta despesa', () {
      final result = _extract(['Pix enviado', 'R\$ 10,00', '10/03/2024'])!;
      expect(result.type, 'expense');
      expect(result.lowConfidence, isNot(contains(ReceiptField.type)));
    });

    test('detecta receita', () {
      final result = _extract([
        'Você recebeu um Pix',
        'R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.type, 'income');
      expect(result.lowConfidence, isNot(contains(ReceiptField.type)));
    });

    test('tipo ambíguo cai em expense com baixa confiança', () {
      final result = _extract(['Comprovante', 'R\$ 10,00', '10/03/2024'])!;
      expect(result.type, 'expense');
      expect(result.lowConfidence, contains(ReceiptField.type));
    });

    test('receita e despesa ao mesmo tempo é ambíguo', () {
      final result = _extract([
        'Pix enviado',
        'Pix recebido',
        'R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.type, 'expense');
      expect(result.lowConfidence, contains(ReceiptField.type));
    });
  });

  group('ReceiptExtractor — favorecido/pagador', () {
    test('remove CPF mascarado na mesma linha', () {
      final result = _extract([
        'Pix enviado',
        'Favorecido: João da Silva CPF: 123.456.789-00',
        'Valor: R\$ 50,00',
        '10/03/2024',
      ])!;
      expect(result.counterparty, 'João da Silva');
      expect(result.description, 'Pix para João da Silva');
    });

    test('usa rótulo nome no bloco de origem', () {
      final result = _extract([
        'Pix recebido',
        'Origem',
        'Nome: Maria Souza',
        'Valor: R\$ 30,00',
        '10/03/2024',
      ])!;
      expect(result.counterparty, 'Maria Souza');
      expect(result.description, 'Pix de Maria Souza');
    });

    test('sem rótulo nome usa a primeira linha útil do bloco', () {
      final result = _extract([
        'Pix enviado',
        'Destino',
        'João Silva',
        'CPF: ***.***.***-**',
        'Valor: R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.counterparty, 'João Silva');
    });

    test('ausência de favorecido não é erro', () {
      final result = _extract(['Pix enviado', 'R\$ 10,00', '10/03/2024'])!;
      expect(result.counterparty, isNull);
      expect(result.description, 'Pix enviado');
    });
  });

  group('ReceiptExtractor — instituição', () {
    test('detecta instituição no cabeçalho', () {
      final result = _extract([
        'Banco do Brasil',
        'Comprovante',
        'R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.institution, 'Banco do Brasil');
    });

    test('não detecta instituição fora das primeiras seis linhas', () {
      final result = _extract([
        'Linha 1',
        'Linha 2',
        'Linha 3',
        'Linha 4',
        'Linha 5',
        'Linha 6',
        'Itaú',
        'R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.institution, '');
    });
  });

  group('ReceiptExtractor — identificador', () {
    test('ID Pix quebrado em duas linhas', () {
      final result = _extract([
        'Pix enviado',
        'E12345678202403',
        '101234ABCDEFGHIJK',
        'Valor: R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.receiptId, 'E12345678202403101234ABCDEFGHIJK');
    });

    test('ID Pix com espaços no meio', () {
      final result = _extract([
        'Pix enviado',
        'E12345678 20240310 1234 ABCDEFGHIJK',
        'Valor: R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.receiptId, 'E12345678202403101234ABCDEFGHIJK');
    });

    test('código de autenticação', () {
      final result = _extract([
        'Pix enviado',
        'Autenticação: 1234567890123456',
        'Valor: R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.receiptId, '1234567890123456');
    });

    test('código de autenticação alfanumérico só com letras', () {
      final result = _extract([
        'Pix enviado',
        'Autenticação: ABCDEFGHIJ',
        'Valor: R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.receiptId, 'ABCDEFGHIJ');
    });

    test('NSU curto não vira identificador', () {
      final result = _extract([
        'Pix enviado',
        'NSU: 12345',
        'Valor: R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(result.receiptId, isNull);
    });
  });

  group('ReceiptExtractor — descrição e metadados', () {
    test('transferência e pagamento', () {
      final transfer = _extract([
        'Transferência realizada',
        'Favorecido: João',
        'Valor: R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(transfer.description, 'Transferência para João');

      final payment = _extract([
        'Pagamento efetuado',
        'Favorecido: Loja X',
        'Valor: R\$ 10,00',
        '10/03/2024',
      ])!;
      expect(payment.description, 'Pagamento para Loja X');
    });

    test('sem palavra-chave usa Comprovante', () {
      final result = _extract(['R\$ 10,00', '10/03/2024'])!;
      expect(result.description, 'Comprovante');
    });

    test('marca origem OCR, conta vazia e descrição limitada a 255', () {
      final result = _extract(['Pix enviado', 'R\$ 10,00', '10/03/2024'])!;
      expect(result.origin, ImportOrigin.ocr);
      expect(result.accountName, '');
      expect(result.description.length, lessThanOrEqualTo(255));
    });
  });
}
