import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/theme/typography.dart';
import 'package:bestfin/core/utils/error_details.dart';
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

  Future<void> _copy(BuildContext context, String details) async {
    await Clipboard.setData(ClipboardData(text: details));
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Detalhes copiados.')));
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final details = describeErrorForUser(error, stackTrace: stackTrace);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: cs.error),
            const SizedBox(height: 16),
            Text(
              'Erro ao carregar os dados do Dashboard.',
              textAlign: TextAlign.center,
              style: tt.titleMedium?.copyWith(color: cs.error),
            ),
            const SizedBox(height: 8),
            Text(
              'Não foi possível carregar os dados. Tente novamente.',
              textAlign: TextAlign.center,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: onRetry,
              child: const Text('Tentar Novamente'),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Material(
                color: cs.surfaceContainerLow,
                borderRadius: context.shapes.button,
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  leading: Icon(
                    Icons.bug_report_outlined,
                    color: cs.onSurfaceVariant,
                  ),
                  title: Text('Detalhes técnicos', style: tt.titleSmall),
                  childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText(
                      details,
                      style: AppTypography.monospace.copyWith(
                        fontSize: tt.bodySmall?.fontSize,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton.icon(
                        onPressed: () => _copy(context, details),
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        label: const Text('Copiar detalhes'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
