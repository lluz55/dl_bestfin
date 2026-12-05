import 'dart:convert';
import 'dart:typed_data';

import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/domain/parsers/ofx_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = OfxParser();
  final now = DateTime(2026, 6, 30);

  String sgml(String transactions) =>
      '''
OFXHEADER:100
DATA:OFXSGML
VERSION:102
ENCODING:USASCII

<OFX>
<BANKMSGSRSV1>
<STMTTRNRS>
<STMTRS>
<BANKTRANLIST>
$transactions
</BANKTRANLIST>
</STMTRS>
</STMTTRNRS>
</BANKMSGSRSV1>
</OFX>
''';

  group('OFX 1.x (SGML)', () {
    test('lê débito, crédito, FITID, NAME/MEMO e entidades', () {
      final result = parser.parse(
        sgml('''
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20260105120000[-3:BRT]
<TRNAMT>-45.90
<FITID>A1
<NAME>PADARIA S&amp;A
<MEMO>Compra no débito
</STMTTRN>
<STMTTRN>
<TRNTYPE>CREDIT
<DTPOSTED>20260106
<TRNAMT>1500.00
<FITID>A2
<MEMO>PIX RECEBIDO
</STMTTRN>
'''),
        now: now,
      );

      expect(result.format, BankStatementFormat.ofx);
      expect(result.isCreditCard, isFalse);
      expect(result.skippedCount, 0);
      expect(result.entries, hasLength(2));

      final debit = result.entries[0];
      expect(debit.type, 'expense');
      expect(debit.amountCents, 4590);
      expect(debit.date, DateTime(2026, 1, 5));
      expect(debit.fitId, 'A1');
      expect(debit.description, 'PADARIA S&A - Compra no débito');

      final credit = result.entries[1];
      expect(credit.type, 'income');
      expect(credit.amountCents, 150000);
      expect(credit.description, 'PIX RECEBIDO');
    });

    test('valor sem sinal usa o TRNTYPE para decidir o sentido', () {
      final result = parser.parse(
        sgml('''
<STMTTRN>
<TRNTYPE>PAYMENT
<DTPOSTED>20260107
<TRNAMT>30.00
<FITID>A3
<NAME>BOLETO
</STMTTRN>
<STMTTRN>
<TRNTYPE>CREDIT
<DTPOSTED>20260107
<TRNAMT>30.00
<FITID>A4
<NAME>ESTORNO
</STMTTRN>
'''),
        now: now,
      );

      expect(result.entries[0].type, 'expense');
      expect(result.entries[0].amountCents, 3000);
      expect(result.entries[1].type, 'income');
    });

    test('lançamentos malformados são ignorados e reportados sem abortar', () {
      final result = parser.parse(
        sgml('''
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20260105
<TRNAMT>-10.00
<FITID>B1
<NAME>OK
</STMTTRN>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>2026XX
<TRNAMT>-1.00
<FITID>B2
<NAME>DATA RUIM
</STMTTRN>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>19990101
<TRNAMT>-1.00
<FITID>B3
<NAME>ANTIGA
</STMTTRN>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20260105
<TRNAMT>0.00
<FITID>B4
<NAME>ZERO
</STMTTRN>
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20260105
<TRNAMT>abc
<FITID>B5
<NAME>VALOR RUIM
</STMTTRN>
'''),
        now: now,
      );

      expect(result.entries, hasLength(1));
      expect(result.entries.single.fitId, 'B1');
      expect(result.skippedCount, 4);
      expect(result.warnings, [
        'Lançamento 2: data inválida',
        'Lançamento 3: data fora da faixa aceita',
        'Lançamento 4: valor zerado',
        'Lançamento 5: valor inválido',
      ]);
    });
  });

  group('OFX 2.x (XML)', () {
    test('lê extrato de cartão com tags fechadas e CDATA', () {
      final result = parser.parse('''
<?xml version="1.0" encoding="UTF-8"?>
<?OFX OFXHEADER="200" VERSION="211"?>
<OFX><CREDITCARDMSGSRSV1><CCSTMTTRNRS><CCSTMTRS><BANKTRANLIST>
<STMTTRN><TRNTYPE>DEBIT</TRNTYPE><DTPOSTED>20260210</DTPOSTED><TRNAMT>-120.50</TRNAMT><FITID>C1</FITID><NAME><![CDATA[MERCADO CENTRAL]]></NAME></STMTTRN>
<STMTTRN><TRNTYPE>CREDIT</TRNTYPE><DTPOSTED>20260211</DTPOSTED><TRNAMT>500.00</TRNAMT><FITID>C2</FITID><MEMO>PAGAMENTO RECEBIDO</MEMO></STMTTRN>
</BANKTRANLIST></CCSTMTRS></CCSTMTTRNRS></CREDITCARDMSGSRSV1></OFX>
''', now: now);

      expect(result.isCreditCard, isTrue);
      expect(result.entries, hasLength(2));
      expect(result.entries[0].description, 'MERCADO CENTRAL');
      expect(result.entries[0].amountCents, 12050);
      expect(result.entries[0].type, 'expense');
      expect(result.entries[1].type, 'income');
      expect(result.entries[1].fitId, 'C2');
    });
  });

  group('validação do arquivo', () {
    test('conteúdo que não é OFX é rejeitado', () {
      expect(
        () => parser.parse('data;descricao;valor\n01/01/2026;x;1,00'),
        throwsA(isA<BankImportException>()),
      );
    });

    test('OFX sem lançamentos é rejeitado', () {
      expect(
        () => parser.parse('<OFX><BANKTRANLIST></BANKTRANLIST></OFX>'),
        throwsA(isA<BankImportException>()),
      );
    });

    test('parseBytes decodifica Latin-1 quando não é UTF-8 válido', () {
      final bytes = Uint8List.fromList(
        latin1.encode(
          sgml('''
<STMTTRN>
<TRNTYPE>DEBIT
<DTPOSTED>20260105
<TRNAMT>-5.00
<FITID>L1
<NAME>PÃO DE AÇÚCAR
</STMTTRN>
'''),
        ),
      );

      final result = parser.parseBytes(bytes, now: now);
      expect(result.entries.single.description, 'PÃO DE AÇÚCAR');
    });
  });
}
