import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/widgets/empty_state.dart';
import 'package:bestfin/core/widgets/skeleton.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:bestfin/features/transactions/presentation/screens/transaction_form_screen.dart';

/// Abre a edição de uma transação a partir só do id
/// (`/transaction/edit?id=...`), carregando-a pelo repositório.
///
/// Usada quando a rota não recebe a transação em `state.extra` — link direto,
/// notificação, ou restauração de navegação, casos em que o `extra` se perde.
class TransactionEditLoaderScreen extends ConsumerStatefulWidget {
  const TransactionEditLoaderScreen({super.key, required this.transactionId});

  final String transactionId;

  @override
  ConsumerState<TransactionEditLoaderScreen> createState() =>
      _TransactionEditLoaderScreenState();
}

class _TransactionEditLoaderScreenState
    extends ConsumerState<TransactionEditLoaderScreen> {
  late Future<TransactionModel?> _transaction;

  @override
  void initState() {
    super.initState();
    _transaction = _load();
  }

  @override
  void didUpdateWidget(TransactionEditLoaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.transactionId != widget.transactionId) {
      _transaction = _load();
    }
  }

  Future<TransactionModel?> _load() {
    return ref
        .read(transactionRepositoryProvider)
        .getTransactionById(widget.transactionId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<TransactionModel?>(
      future: _transaction,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(title: const Text('Editar transação')),
            body: const SkeletonList(
              itemCount: 5,
              semanticsLabel: 'Carregando transação',
            ),
          );
        }
        final transaction = snapshot.data;
        if (snapshot.hasError || transaction == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Editar transação')),
            body: Center(
              child: EmptyState(
                title: 'Transação não encontrada',
                description: snapshot.hasError
                    ? 'Não foi possível carregar esta transação.'
                    : 'Ela pode ter sido excluída ou ainda não foi '
                          'sincronizada neste aparelho.',
                icon: Icons.search_off_rounded,
                actionLabel: 'Ver transações',
                onAction: () => context.go('/transactions'),
              ),
            ),
          );
        }
        return TransactionFormScreen(transaction: transaction);
      },
    );
  }
}
