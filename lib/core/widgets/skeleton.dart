import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';

/// Bloco cinza de placeholder — a unidade dos skeletons de carregamento.
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height = 14,
    this.borderRadius,
    this.shape = BoxShape.rectangle,
  });

  final double? width;
  final double height;

  /// Padrão: `context.shapes.chip`. Ignorado quando [shape] é círculo.
  final BorderRadius? borderRadius;
  final BoxShape shape;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.colorScheme.surfaceContainerHighest,
        shape: shape,
        borderRadius: shape == BoxShape.circle
            ? null
            : (borderRadius ?? context.shapes.chip),
      ),
    );
  }
}

/// Envolve um layout de [SkeletonBox] com a animação de "pulsar" e o anuncia
/// a leitores de tela como carregamento (os blocos em si são decorativos).
///
/// Uma única animação para o grupo inteiro — os blocos não animam um a um.
class SkeletonGroup extends StatelessWidget {
  const SkeletonGroup({
    super.key,
    required this.child,
    this.semanticsLabel = 'Carregando',
  });

  final Widget child;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final pulsing = MediaQuery.disableAnimationsOf(context)
        ? child
        : child
              .animate(onPlay: (controller) => controller.repeat(reverse: true))
              .fade(
                begin: 1,
                end: 0.45,
                duration: 900.ms,
                curve: Curves.easeInOut,
              );
    return Semantics(
      label: semanticsLabel,
      liveRegion: true,
      child: ExcludeSemantics(child: RepaintBoundary(child: pulsing)),
    );
  }
}

/// Placeholder de um card (saldo, gráfico, widget do dashboard).
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key, this.height = 120});

  final double height;

  @override
  Widget build(BuildContext context) {
    return SkeletonBox(
      width: double.infinity,
      height: height,
      borderRadius: context.shapes.card,
    );
  }
}

/// Placeholder de um item de lista com ícone, duas linhas de texto e valor —
/// mesma métrica do `TransactionTile`.
class SkeletonListTile extends StatelessWidget {
  const SkeletonListTile({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      color: context.colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: context.shapes.transactionTile,
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            SkeletonBox(width: 44, height: 44, shape: BoxShape.circle),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FractionallySizedBox(
                    widthFactor: 0.7,
                    child: SkeletonBox(height: 14),
                  ),
                  SizedBox(height: 8),
                  FractionallySizedBox(
                    widthFactor: 0.4,
                    child: SkeletonBox(height: 10),
                  ),
                ],
              ),
            ),
            SizedBox(width: 16),
            SkeletonBox(width: 72, height: 14),
          ],
        ),
      ),
    );
  }
}

/// Skeleton de uma lista de itens ([SkeletonListTile]), opcionalmente com um
/// card de resumo no topo. Não rola: é exibido só enquanto os dados carregam.
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.itemCount = 8,
    this.showHeaderCard = false,
    this.semanticsLabel = 'Carregando',
  });

  final int itemCount;
  final bool showHeaderCard;
  final String semanticsLabel;

  @override
  Widget build(BuildContext context) {
    return SkeletonGroup(
      semanticsLabel: semanticsLabel,
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        children: [
          if (showHeaderCard)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SkeletonCard(height: 132),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SkeletonBox(width: 96, height: 20),
            ),
          ),
          for (int i = 0; i < itemCount; i++) const SkeletonListTile(),
        ],
      ),
    );
  }
}
