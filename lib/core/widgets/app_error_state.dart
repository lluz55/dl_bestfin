import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/theme/typography.dart';
import 'package:bestfin/core/utils/error_details.dart';

/// Estado de erro padrão do app.
///
/// Substitui os `Center(child: Text('Erro: $e'))` espalhados pelas telas:
/// mensagem amigável, botão "Tentar novamente" opcional e um bloco expansível
/// com o detalhe técnico (caminhos de arquivo redigidos por
/// [describeErrorForUser]) que pode ser copiado para um relato de problema.
///
/// Use [compact] quando o erro aparece dentro de um card/seção pequena — nesse
/// caso o widget ocupa uma linha e não mostra o bloco de detalhes.
class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    required this.error,
    this.stackTrace,
    this.onRetry,
    this.title = 'Não foi possível carregar os dados.',
    this.message = 'Tente novamente em instantes.',
    this.compact = false,
    this.showDetails = true,
  });

  /// Variante de uma linha, para cards e seções internas.
  const AppErrorState.compact({
    super.key,
    required this.error,
    this.stackTrace,
    this.onRetry,
    this.title = 'Não foi possível carregar os dados.',
    this.message = 'Tente novamente em instantes.',
    this.showDetails = false,
  }) : compact = true;

  final Object error;
  final StackTrace? stackTrace;
  final VoidCallback? onRetry;
  final String title;
  final String message;
  final bool compact;
  final bool showDetails;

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

    if (compact) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(Icons.error_outline_rounded, size: 20, color: cs.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            if (onRetry != null)
              IconButton(
                onPressed: onRetry,
                tooltip: 'Tentar novamente',
                icon: const Icon(Icons.refresh_rounded),
              ),
          ],
        ),
      );
    }

    final details = describeErrorForUser(error, stackTrace: stackTrace);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 48, color: cs.error),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: tt.titleMedium?.copyWith(color: cs.error),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: onRetry,
                child: const Text('Tentar Novamente'),
              ),
            ],
            if (showDetails) ...[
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
          ],
        ),
      ),
    );
  }
}
