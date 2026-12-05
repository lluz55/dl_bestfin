import 'package:bestfin/core/theme/app_theme.dart';
import 'package:bestfin/features/accounts/presentation/providers/accounts_provider.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';
import 'package:bestfin/features/credit_cards/presentation/providers/credit_cards_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:bestfin/features/transactions/presentation/widgets/transaction_filters.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeAccountsProvider.overrideWithValue(const []),
          allFlatCategoriesProvider.overrideWithValue(const []),
          creditCardsStreamProvider.overrideWith(
            (ref) => Stream.value(const []),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: TransactionFiltersWidget()),
        ),
      ),
    );
    await tester.pump();
    return ProviderScope.containerOf(
      tester.element(find.byType(TransactionFiltersWidget)),
    );
  }

  testWidgets('aplica o texto com debounce e limpa pelo botão', (
    tester,
  ) async {
    final container = await pump(tester);

    await tester.enterText(find.byType(TextField), '  uber ');
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      container.read(transactionFiltersProvider).query,
      isEmpty,
      reason: 'ainda dentro do debounce',
    );

    await tester.pump(const Duration(milliseconds: 150));
    expect(container.read(transactionFiltersProvider).query, 'uber');

    // O chip de busca ativa tem o mesmo tooltip: toca no botão do campo.
    final clearButton = find.descendant(
      of: find.byType(TextField),
      matching: find.byTooltip('Limpar busca'),
    );
    await tester.tap(clearButton);
    await tester.pump();
    expect(container.read(transactionFiltersProvider).query, isEmpty);
    expect(clearButton, findsNothing);
    // Deixa expirar os timers de tooltip/animação antes do teardown.
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('Enter aplica na hora e texto de fora sincroniza o campo', (
    tester,
  ) async {
    final container = await pump(tester);

    await tester.enterText(find.byType(TextField), 'mercado');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(container.read(transactionFiltersProvider).query, 'mercado');

    container
        .read(transactionFiltersProvider.notifier)
        .update((f) => f.copyWith(clearQuery: true));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.pump(const Duration(seconds: 2));
  });
}
