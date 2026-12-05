import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/theme/app_theme.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/widgets/transaction_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Tile sem conta nem categoria: não depende de providers de dados.
TransactionModel _tx({
  required DateTime date,
  bool isCompleted = false,
  String? creditCardId,
  String? recurringRuleId,
}) {
  return TransactionModel(
    id: 't1',
    date: date,
    description: 'Assinatura',
    type: TransactionType.expense,
    isCompleted: isCompleted,
    isConfirmed: true,
    creditCardId: creditCardId,
    recurringRuleId: recurringRuleId,
    createdAt: date,
    updatedAt: date,
    entries: const [],
  );
}

Future<void> _pump(WidgetTester tester, TransactionModel tx) async {
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(body: TransactionTile(transaction: tx)),
      ),
    ),
  );
  await tester.pump();
}

/// Tooltip do selo: o único posicionado sobre o ícone.
String? _badge(WidgetTester tester) {
  final finder = find.descendant(
    of: find.byType(Positioned),
    matching: find.byType(Tooltip),
  );
  if (finder.evaluate().isEmpty) return null;
  return tester.widget<Tooltip>(finder.first).message;
}

List<String?> _inline(WidgetTester tester) => [
  for (final tooltip in tester.widgetList<Tooltip>(find.byType(Tooltip)))
    tooltip.message,
];

void main() {
  final today = DateTime.now();

  testWidgets('atrasada vence cartão e recorrente no selo', (tester) async {
    await _pump(
      tester,
      _tx(
        date: today.subtract(const Duration(days: 3)),
        creditCardId: 'card',
        recurringRuleId: 'rule',
      ),
    );

    expect(_badge(tester), 'Atrasada');
    expect(_inline(tester), containsAll(['Cartão de crédito', 'Recorrente']));
  });

  testWidgets('agendada usa o relógio e vence o cartão', (tester) async {
    await _pump(
      tester,
      _tx(date: today.add(const Duration(days: 10)), creditCardId: 'card'),
    );

    expect(_badge(tester), 'Agendada');
    expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
    expect(find.byIcon(Icons.error_outline_rounded), findsNothing);
  });

  testWidgets('concluída sem atributos não tem selo', (tester) async {
    await _pump(tester, _tx(date: today, isCompleted: true));
    expect(_badge(tester), isNull);
  });

  testWidgets('concluída no cartão e recorrente: cartão no selo', (
    tester,
  ) async {
    await _pump(
      tester,
      _tx(
        date: today,
        isCompleted: true,
        creditCardId: 'card',
        recurringRuleId: 'rule',
      ),
    );
    expect(_badge(tester), 'Cartão de crédito');
  });
}
