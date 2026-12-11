import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quick_actions/quick_actions.dart';

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/router/app_router.dart';
import 'package:bestfin/features/transactions/presentation/providers/transaction_form_modal_provider.dart';

const _expense = 'new_expense';
const _income = 'new_income';
const _import = 'import_receipt';

/// Atalhos do ícone do app (toque longo no launcher do Android).
/// No Linux o plugin não existe — vira no-op.
void registerAppShortcuts(WidgetRef ref) {
  if (!Platform.isAndroid) return;
  const actions = QuickActions();
  unawaited(actions.initialize((type) {
    final modal = ref.read(transactionFormModalProvider.notifier);
    switch (type) {
      case _expense:
        ref.read(appRouterProvider).go('/home');
        modal.open(type: TransactionType.expense);
      case _income:
        ref.read(appRouterProvider).go('/home');
        modal.open(type: TransactionType.income);
      case _import:
        ref.read(appRouterProvider).go('/pdf-import');
    }
  }));
  unawaited(actions.setShortcutItems(const [
    ShortcutItem(type: _expense, localizedTitle: 'Nova despesa'),
    ShortcutItem(type: _income, localizedTitle: 'Nova receita'),
    ShortcutItem(type: _import, localizedTitle: 'Importar comprovante'),
  ]));
}
