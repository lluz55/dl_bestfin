import 'dart:io';

import 'package:bestfin/cli/category_backtest.dart';
import 'package:bestfin/cli/cli_main.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  const categories = [
    (id: 'cat-secret-transport', name: 'Transporte'),
    (id: 'cat-secret-food', name: 'Alimentação'),
  ];

  Future<void> seed(AppDatabase database) async {
    for (final category in categories) {
      await database
          .into(database.categories)
          .insert(
            CategoriesCompanion.insert(
              id: category.id,
              name: category.name,
              icon: 'restaurant',
              color: '#fff',
              type: 'expense',
            ),
            mode: InsertMode.insertOrReplace,
          );
    }

    final now = DateTime(2026, 6, 30);
    for (var i = 0; i < 30; i++) {
      final isTransport = i.isEven;
      await database
          .into(database.transactions)
          .insert(
            TransactionsCompanion.insert(
              id: 'tx-secret-$i',
              date: now.subtract(Duration(days: 29 - i)),
              description: isTransport
                  ? 'Segredo Uber Trip ${1000 + i}'
                  : 'Segredo Mercado Bom Preço ${2000 + i}',
              type: 'expense',
              categoryId: Value(
                isTransport ? 'cat-secret-transport' : 'cat-secret-food',
              ),
            ),
          );
    }
  }

  test('imprime somente números agregados, por sinal e total', () async {
    await seed(db);
    final out = StringBuffer();

    final code = await runCategoryBacktest(
      db: db,
      out: out,
      now: DateTime(2026, 6, 30),
    );

    expect(code, 0);
    final text = out.toString();
    expect(text, contains('Transações avaliadas: 30'));
    expect(text, contains('Previsões: '));
    expect(text, contains('cobertura '));
    expect(text, contains('Acertos: '));
    expect(text, contains('Por sinal:'));

    // Um bloco de números por sinal, na ordem canônica.
    expect(text.indexOf('entity'), lessThan(text.indexOf('description')));
    expect(text.indexOf('description'), lessThan(text.indexOf('tokens')));
    expect(text.indexOf('tokens'), lessThan(text.indexOf('general')));
    expect(text, contains('Cobertura sem fallback: '));

    // Nenhum dado do usuário pode aparecer na saída.
    expect(text, isNot(contains('Segredo')));
    expect(text, isNot(contains('Uber')));
    expect(text, isNot(contains('Mercado')));
    expect(text, isNot(contains('Transporte')));
    expect(text, isNot(contains('Alimentação')));
    expect(text, isNot(contains('tx-secret')));
    expect(text, isNot(contains('cat-secret')));
  });

  test('banco vazio sai com 0 e mostra zeros', () async {
    final out = StringBuffer();
    final code = await runCategoryBacktest(
      db: db,
      out: out,
      now: DateTime(2026, 6, 30),
    );

    expect(code, 0);
    expect(out.toString(), contains('Transações avaliadas: 0'));
    expect(out.toString(), contains('Previsões: 0 (cobertura 0.0%)'));
  });

  test('dispatch: --help sai com 0', () async {
    expect(await runCli(const ['debug', 'category-backtest', '--help']), 0);
  });

  test('dispatch: banco inexistente sai com 1 sem criar arquivo', () async {
    final path =
        '/tmp/bestfin-backtest-inexistente-'
        '${DateTime.now().microsecondsSinceEpoch}.sqlite';

    expect(await runCli(['debug', 'category-backtest', '--db', path]), 1);
    expect(File(path).existsSync(), isFalse);
  });

  test('dispatch: roda o backtest sobre o banco informado', () async {
    final tmp = Directory.systemTemp.createTempSync('bestfin-backtest-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/bestfin.sqlite';

    final fileDb = AppDatabase.forTesting(NativeDatabase(File(path)));
    await seed(fileDb);
    await fileDb.close();

    expect(await runCli(['debug', 'category-backtest', '--db', path]), 0);
  });

  test('dispatch: comando debug desconhecido sai com 2', () async {
    expect(await runCli(const ['debug', 'nao-existe']), 2);
  });
}
