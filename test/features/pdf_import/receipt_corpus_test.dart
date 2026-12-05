import 'dart:convert';
import 'dart:io';

import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/receipt_extractor.dart';
import 'package:flutter_test/flutter_test.dart';

/// Corpus de comprovantes da tarefa 82 (§12): cada `<nome>.json` é um
/// `RecognizedDocument` capturado com `bestfin debug ocr-dump` (anonimizado) e
/// `<nome>.expected.json` traz os campos corretos. Ver o README da pasta.
const _corpusDir = 'test/features/pdf_import/fixtures/receipts';

/// Tamanho mínimo do corpus para as metas valerem.
const _minCorpusSize = 20;

class _Fixture {
  _Fixture(this.name, this.document, this.expected);

  final String name;
  final RecognizedDocument document;
  final Map<String, dynamic> expected;
}

List<_Fixture> _loadCorpus() {
  final dir = Directory(_corpusDir);
  if (!dir.existsSync()) return const [];
  final fixtures = <_Fixture>[];
  final files =
      dir
          .listSync()
          .whereType<File>()
          .where(
            (f) =>
                f.path.endsWith('.json') && !f.path.endsWith('.expected.json'),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in files) {
    final base = file.path.substring(0, file.path.length - '.json'.length);
    final expectedFile = File('$base.expected.json');
    if (!expectedFile.existsSync()) continue;
    fixtures.add(
      _Fixture(
        base.split('/').last,
        RecognizedDocument.fromJson(
          jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
        ),
        jsonDecode(expectedFile.readAsStringSync()) as Map<String, dynamic>,
      ),
    );
  }
  return fixtures;
}

String? _isoDate(DateTime? date) => date == null
    ? null
    : '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}';

/// Acerto de um campo no corpus: só conta onde o esperado existe.
class _Rate {
  int hits = 0;
  int total = 0;

  void add({required bool applicable, required bool hit}) {
    if (!applicable) return;
    total++;
    if (hit) hits++;
  }

  double get value => total == 0 ? 1 : hits / total;

  @override
  String toString() => '$hits/$total (${(value * 100).toStringAsFixed(1)}%)';
}

void main() {
  final corpus = _loadCorpus();
  // Relógio fixo: sem data no comprovante o extrator usa "hoje", e o
  // esperado nunca deve depender do dia em que o teste roda.
  final extractor = ReceiptExtractor(clock: () => DateTime(2099, 1, 1));

  group('corpus de comprovantes (${corpus.length} fixtures)', () {
    for (final fixture in corpus) {
      test(fixture.name, () {
        final tx = extractor.extract(fixture.document);
        final expected = fixture.expected;
        expect(tx, isNotNull, reason: 'nenhuma transação extraída');
        // Valor errado só é aceitável com aviso de baixa confiança (§12).
        if (tx!.amountCents != expected['amountCents']) {
          expect(
            tx.lowConfidence,
            contains(ReceiptField.amount),
            reason: 'valor errado sem marca de baixa confiança',
          );
        }
      });
    }

    test(
      'metas de acerto do §12',
      () {
        final amount = _Rate();
        final date = _Rate();
        final type = _Rate();
        final counterparty = _Rate();
        final receiptId = _Rate();
        var silentWrongAmount = 0;

        for (final fixture in corpus) {
          final tx = extractor.extract(fixture.document);
          final e = fixture.expected;
          final amountOk = tx?.amountCents == e['amountCents'];
          amount.add(applicable: true, hit: amountOk);
          if (!amountOk &&
              !(tx?.lowConfidence.contains(ReceiptField.amount) ?? false)) {
            silentWrongAmount++;
          }
          date.add(applicable: true, hit: _isoDate(tx?.date) == e['date']);
          type.add(applicable: true, hit: tx?.type == e['type']);
          counterparty.add(
            applicable: e['counterparty'] != null,
            hit: tx?.counterparty == e['counterparty'],
          );
          receiptId.add(
            applicable: e['receiptId'] != null,
            hit: tx?.receiptId == e['receiptId'],
          );
        }

        final report =
            'valor $amount, data $date, tipo $type, '
            'favorecido $counterparty, id $receiptId, '
            'valor errado sem aviso: $silentWrongAmount';
        expect(amount.value, greaterThanOrEqualTo(0.95), reason: report);
        expect(date.value, greaterThanOrEqualTo(0.90), reason: report);
        expect(type.value, greaterThanOrEqualTo(0.90), reason: report);
        expect(counterparty.value, greaterThanOrEqualTo(0.75), reason: report);
        expect(receiptId.value, greaterThanOrEqualTo(0.85), reason: report);
        expect(silentWrongAmount, 0, reason: report);
      },
      skip: corpus.length < _minCorpusSize
          ? 'corpus incompleto (${corpus.length}/$_minCorpusSize): '
                'depende dos comprovantes do dono do projeto'
          : false,
    );
  });

  group('RecognizedDocument JSON', () {
    test('ida e volta preserva texto e geometria', () {
      const document = RecognizedDocument(
        lines: [
          RecognizedLine(
            text: 'Valor R\$ 10,00',
            top: 10,
            left: 4.5,
            width: 120,
            height: 14,
          ),
        ],
      );
      final restored = RecognizedDocument.fromJson(
        jsonDecode(jsonEncode(document.toJson())) as Map<String, dynamic>,
      );
      final line = restored.lines.single;
      expect(line.text, 'Valor R\$ 10,00');
      expect(line.left, 4.5);
      expect(line.bottom, 24);
    });

    test('entrada malformada não lança', () {
      expect(RecognizedDocument.fromJson(const {}).lines, isEmpty);
      expect(
        RecognizedDocument.fromJson(const {
          'lines': [
            'x',
            {'text': 'ok'},
          ],
        }).lines.single.text,
        'ok',
      );
    });
  });
}
