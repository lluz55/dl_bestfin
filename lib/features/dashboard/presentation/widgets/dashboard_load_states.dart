import 'package:flutter/material.dart';

import 'package:bestfin/core/widgets/app_error_state.dart';
import 'package:bestfin/core/widgets/skeleton.dart';

/// Placeholder do carregamento inicial do dashboard — ocupa o lugar do saldo
/// e dos primeiros cards em vez de um spinner central.
class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(horizontal: 16),
      child: SkeletonGroup(
        semanticsLabel: 'Carregando seu resumo financeiro',
        child: Column(
          children: [
            SkeletonCard(height: 180),
            SizedBox(height: 12),
            SkeletonCard(height: 96),
            SizedBox(height: 12),
            SkeletonCard(height: 220),
            SizedBox(height: 12),
            SkeletonCard(height: 160),
          ],
        ),
      ),
    );
  }
}

/// Estado de erro do dashboard: mensagem amigável, "Tentar Novamente" e um
/// bloco expansível com o detalhe técnico (sem caminhos de arquivo/banco),
/// que pode ser copiado para um relato de problema.
///
/// Implementado sobre o [AppErrorState] compartilhado — o dashboard apenas
/// personaliza os textos.
class DashboardError extends StatelessWidget {
  const DashboardError({
    super.key,
    required this.error,
    required this.onRetry,
    this.stackTrace,
  });

  final Object error;
  final StackTrace? stackTrace;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppErrorState(
      error: error,
      stackTrace: stackTrace,
      onRetry: onRetry,
      title: 'Erro ao carregar os dados do Dashboard.',
      message: 'Não foi possível carregar os dados. Tente novamente.',
    );
  }
}
