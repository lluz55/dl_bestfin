import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/theme/typography.dart';
import 'package:bestfin/core/utils/currency_formatter.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/widgets/category_icon.dart';
import 'package:bestfin/core/constants/account_types.dart';
import 'package:bestfin/features/accounts/presentation/providers/accounts_provider.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/categories/presentation/providers/categories_provider.dart';

/// Papel de cor de um atributo do tile (resolvido contra o `ColorScheme`).
enum _AttributeTone { alert, scheduled, neutral }

/// Atributo secundário de uma transação (atrasada, agendada, cartão,
/// recorrente, vale). O de maior prioridade vira o selo sobre o ícone; os
/// demais aparecem como ícones pequenos na linha de subtítulo.
class _TileAttribute {
  const _TileAttribute(this.icon, this.label, this.tone);

  final IconData icon;
  final String label;
  final _AttributeTone tone;

  Color color(ColorScheme cs) => switch (tone) {
    _AttributeTone.alert => cs.tertiary,
    _AttributeTone.scheduled => cs.secondary,
    _AttributeTone.neutral => cs.onSurfaceVariant,
  };
}

class TransactionTile extends ConsumerWidget {
  const TransactionTile({
    super.key,
    required this.transaction,
    this.onTap,
    this.onDelete,
    this.onClone,
    this.onMarkAsPaid,
    this.onLongPress,
    this.selectionMode = false,
    this.selected = false,
  });

  final TransactionModel transaction;
  final VoidCallback? onTap;
  final Future<void> Function()? onDelete;
  final VoidCallback? onClone;
  final Future<void> Function()? onMarkAsPaid;

  /// Long-press para entrar no modo de seleção em massa.
  final VoidCallback? onLongPress;

  /// Quando true, o tile exibe um indicador de seleção e desabilita o swipe.
  final bool selectionMode;
  final bool selected;

  /// Lado do selo e do ícone base.
  static const double _iconSize = 44;
  static const double _badgeSize = 20;
  static const double _badgeIconSize = 13;
  static const double _inlineAttributeIconSize = 12;

  Future<void> _markAsPaid(BuildContext context) async {
    await onMarkAsPaid?.call();
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transação marcada como paga')),
      );
    }
  }

  /// Atributos da transação em ordem de prioridade:
  /// atrasada > agendada > cartão > recorrente > dividida > vale.
  List<_TileAttribute> _attributes(AccountType? accountType) {
    final isVoucher =
        accountType == AccountType.foodVoucher ||
        accountType == AccountType.mealVoucher;
    return [
      // Atrasada (pendente com data de hoje/passada): precisa de ação —
      // ícone de alerta, nunca o relógio.
      if (transaction.isOverdue)
        const _TileAttribute(
          Icons.error_outline_rounded,
          'Atrasada',
          _AttributeTone.alert,
        ),
      // Agendada (data futura): o relógio é reservado exclusivamente para
      // transações que ainda vão acontecer.
      if (transaction.isScheduled)
        const _TileAttribute(
          Icons.schedule_rounded,
          'Agendada',
          _AttributeTone.scheduled,
        ),
      if (transaction.creditCardId != null)
        const _TileAttribute(
          Icons.credit_card_rounded,
          'Cartão de crédito',
          _AttributeTone.neutral,
        ),
      if (transaction.recurringRuleId != null)
        const _TileAttribute(
          Icons.repeat_rounded,
          'Recorrente',
          _AttributeTone.neutral,
        ),
      // Dividida em várias categorias (tarefa 31): sem isso a transação
      // dividida é indistinguível de uma transação com categoria única.
      if (transaction.isSplit)
        const _TileAttribute(
          Icons.call_split_rounded,
          'Dividida em categorias',
          _AttributeTone.neutral,
        ),
      if (isVoucher)
        _TileAttribute(
          accountType!.defaultIcon,
          accountType.label,
          _AttributeTone.neutral,
        ),
    ];
  }

  /// Descrição lida por leitores de tela: tipo, título, valor, data e
  /// atributos — substitui a leitura fragmentada dos textos/ícones do tile.
  String _semanticLabel({
    required String title,
    required String amountText,
    required List<_TileAttribute> attributes,
  }) {
    final typeLabel = switch (transaction.type) {
      TransactionType.income => 'Receita',
      TransactionType.transfer => 'Transferência',
      _ => 'Despesa',
    };
    final parts = <String>[
      '$typeLabel: $title',
      CurrencyFormatter.valuesHidden ? 'valor oculto' : amountText,
      DateFormatter.formatRelativeDate(transaction.date),
      if (transaction.type != TransactionType.transfer &&
          transaction.entity != null)
        transaction.entity!.name,
      if (transaction.type != TransactionType.transfer &&
          transaction.category != null)
        'categoria ${transaction.category!.name}',
      for (final attribute in attributes) attribute.label,
      if (transaction.isGrouped) 'parte de um lançamento agrupado',
    ];
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final colors = context.customColors;
    final shapes = context.shapes;

    final isIncome = transaction.type == TransactionType.income;
    final isTransfer = transaction.type == TransactionType.transfer;

    // Só o tipo da conta interessa ao tile (selo de vale): o `select` evita
    // reconstruir todos os tiles a cada mudança de saldo de qualquer conta.
    final accountId = transaction.accountId;
    final accountType = accountId == null
        ? null
        : ref.watch(
            activeAccountsByIdProvider.select((m) => m[accountId]?.type),
          );

    final amountColor = isIncome
        ? colors.income
        : isTransfer
        ? colors.transfer
        : colors.expense;

    final sign = isIncome
        ? '+'
        : isTransfer
        ? ''
        : '-';

    // ── Icon widget ─────────────────────────────────────────────────────────
    Widget baseIcon;
    if (isTransfer) {
      baseIcon = Container(
        width: _iconSize,
        height: _iconSize,
        decoration: BoxDecoration(
          color: colors.transfer.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(Icons.swap_horiz_rounded, color: colors.transfer, size: 20),
      );
    } else if (transaction.category != null) {
      final cat = transaction.category!;
      // Look up the enriched category from the tree to get parent info.
      // O `select` devolve só os campos visuais (record com igualdade
      // estrutural), então o tile reconstrói apenas se a categoria dele mudar.
      final enriched = ref.watch(
        allFlatCategoriesByIdProvider.select((m) {
          final c = m[cat.id];
          if (c == null) return null;
          return (
            icon: c.icon,
            color: c.color,
            parentIcon: c.parentIcon,
            parentColor: c.parentColor,
          );
        }),
      );
      baseIcon = CategoryIcon(
        icon: enriched?.icon ?? cat.icon,
        color: enriched?.color ?? cat.color,
        parentIcon: enriched != null ? enriched.parentIcon : cat.parentIcon,
        parentColor: enriched != null ? enriched.parentColor : cat.parentColor,
        size: _iconSize,
      );
    } else {
      baseIcon = Container(
        width: _iconSize,
        height: _iconSize,
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh,
          borderRadius: shapes.transactionTile,
        ),
        child: Icon(
          isIncome ? Icons.arrow_downward : Icons.arrow_upward,
          color: cs.onSurfaceVariant,
          size: 20,
        ),
      );
    }

    final isPending = transaction.isPending;

    // No máximo UM selo sobre o ícone (o atributo de maior prioridade), em
    // tamanho legível; os demais atributos descem para a linha de subtítulo.
    final attributes = _attributes(accountType);
    final badge = attributes.firstOrNull;
    final inlineAttributes = attributes.skip(1).toList(growable: false);

    Widget iconWidget;
    if (badge != null) {
      iconWidget = SizedBox(
        width: _iconSize,
        height: _iconSize,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            baseIcon,
            // Canto superior direito: o único livre no ícone composto de
            // subcategoria (pai em cima à esquerda, filho embaixo à direita).
            Positioned(
              right: -4,
              top: -4,
              child: Tooltip(
                message: badge.label,
                child: Container(
                  width: _badgeSize,
                  height: _badgeSize,
                  decoration: BoxDecoration(
                    color: cs.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: cs.outlineVariant),
                  ),
                  child: Center(
                    child: Icon(
                      badge.icon,
                      size: _badgeIconSize,
                      color: badge.color(cs),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      iconWidget = baseIcon;
    }

    final dateStyle = AppTypography.monospace.copyWith(
      fontSize: tt.labelSmall?.fontSize,
      color: cs.onSurfaceVariant.withValues(alpha: 0.7),
    );

    // Atributos que não couberam no selo: ícones pequenos ao fim do subtítulo.
    final inlineAttributeWidgets = <Widget>[
      for (final attribute in inlineAttributes) ...[
        const SizedBox(width: 6),
        Tooltip(
          message: attribute.label,
          child: Icon(
            attribute.icon,
            size: _inlineAttributeIconSize,
            color: attribute.color(cs),
          ),
        ),
      ],
    ];

    // ── Subtitle line ────────────────────────────────────────────────────────
    Widget subtitleWidget;
    if (isTransfer) {
      subtitleWidget = Row(
        children: [
          Text(
            DateFormatter.formatRelativeDate(transaction.date),
            style: dateStyle,
          ),
          ...inlineAttributeWidgets,
        ],
      );
    } else {
      subtitleWidget = Row(
        children: [
          if (transaction.entity != null) ...[
            Flexible(
              child: Text(
                transaction.entity!.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.bodySmall?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Container(
              width: 3,
              height: 3,
              decoration: BoxDecoration(
                color: cs.onSurfaceVariant.withValues(alpha: 0.4),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              DateFormatter.formatRelativeDate(transaction.date),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: dateStyle,
            ),
          ),
          ...inlineAttributeWidgets,
        ],
      );
    }

    final String title;
    if (isTransfer) {
      // Só os nomes das duas contas da transferência são observados.
      final fromId = transaction.fromAccountId;
      final toId = transaction.toAccountId;
      final fromName = fromId == null
          ? null
          : ref.watch(
              activeAccountsByIdProvider.select((m) => m[fromId]?.name),
            );
      final toName = toId == null
          ? null
          : ref.watch(activeAccountsByIdProvider.select((m) => m[toId]?.name));
      title = '${fromName ?? '—'} → ${toName ?? '—'}';
    } else {
      title = transaction.description;
    }

    final amountText =
        '$sign${CurrencyFormatter.formatCents(transaction.amount)}';

    // ── Card tile ────────────────────────────────────────────────────────────
    Widget tile = Card(
      elevation: 0,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
      color: selected ? cs.secondaryContainer : cs.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: shapes.transactionTile),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: shapes.transactionTile,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              if (selectionMode) ...[
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  color: selected ? cs.primary : cs.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
              ],
              // Um único rótulo semântico para o conteúdo do tile (tipo,
              // título, valor, data e atributos); o menu de ações ao lado
              // continua sendo um nó próprio.
              Expanded(
                child: Semantics(
                  label: _semanticLabel(
                    title: title,
                    amountText: amountText,
                    attributes: attributes,
                  ),
                  selected: selectionMode ? selected : null,
                  excludeSemantics: true,
                  child: Row(
                    children: [
                      iconWidget,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    title,
                                    style: tt.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w600,
                                      color: cs.onSurface,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (transaction.isGrouped) ...[
                                  const SizedBox(width: 6),
                                  Tooltip(
                                    message: 'Parte de um lançamento agrupado',
                                    child: Icon(
                                      Icons.layers_rounded,
                                      size: 14,
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 4),
                            subtitleWidget,
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (transaction.sentiment != null) ...[
                            Text(
                              transaction.sentiment!.emoji,
                              style: context.textTheme.bodyMedium,
                            ),
                            const SizedBox(width: 6),
                          ],
                          Text(
                            amountText,
                            style: tt.titleSmall?.copyWith(
                              color: amountColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              // Alternativa ao swipe: menu de ações (duplicar/excluir) acessível
              // por toque, para quem não descobre ou não consegue usar o gesto.
              if (!selectionMode &&
                  (onClone != null ||
                      onDelete != null ||
                      (isPending && onMarkAsPaid != null)))
                PopupMenuButton<String>(
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: cs.onSurfaceVariant,
                  ),
                  iconSize: 20,
                  tooltip: 'Mais ações',
                  padding: EdgeInsets.zero,
                  position: PopupMenuPosition.under,
                  onSelected: (value) {
                    if (value == 'markAsPaid') {
                      _markAsPaid(context);
                    } else if (value == 'duplicate') {
                      onClone?.call();
                    } else if (value == 'delete') {
                      onDelete?.call();
                    }
                  },
                  itemBuilder: (context) => [
                    // Confirmar fica no menu: um check fixo na linha lia-se
                    // como "já confirmada" — o ícone da lista é só do pendente.
                    if (isPending && onMarkAsPaid != null)
                      PopupMenuItem<String>(
                        value: 'markAsPaid',
                        child: Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              size: 20,
                              color: cs.tertiary,
                            ),
                            const SizedBox(width: 12),
                            const Text('Marcar como pago'),
                          ],
                        ),
                      ),
                    if (onClone != null)
                      PopupMenuItem<String>(
                        value: 'duplicate',
                        child: Row(
                          children: [
                            Icon(
                              Icons.copy_rounded,
                              size: 20,
                              color: cs.onSurfaceVariant,
                            ),
                            const SizedBox(width: 12),
                            const Text('Duplicar'),
                          ],
                        ),
                      ),
                    if (onDelete != null)
                      PopupMenuItem<String>(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              size: 20,
                              color: cs.error,
                            ),
                            const SizedBox(width: 12),
                            Text('Excluir', style: TextStyle(color: cs.error)),
                          ],
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );

    // ── Swipe actions ────────────────────────────────────────────────────────
    // No modo de seleção o swipe é desabilitado — o gesto conflitaria com a
    // rolagem/marcação e a exclusão passa a ser feita pela barra de seleção.
    final hasSwipe = !selectionMode && (onClone != null || onDelete != null);
    if (!hasSwipe) return tile;

    final swipeDirection = (onClone != null && onDelete != null)
        ? DismissDirection.horizontal
        : onClone != null
        ? DismissDirection.startToEnd
        : DismissDirection.endToStart;

    return Dismissible(
      key: Key(transaction.id),
      direction: swipeDirection,
      // Left-to-right: clone (blue)
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: shapes.transactionTile,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.copy_rounded, color: cs.onPrimaryContainer),
            const SizedBox(width: 6),
            Text(
              'Duplicar',
              style: tt.labelMedium?.copyWith(
                color: cs.onPrimaryContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      // Right-to-left: delete (red)
      secondaryBackground: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: cs.errorContainer,
          borderRadius: shapes.transactionTile,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Apagar',
              style: tt.labelMedium?.copyWith(
                color: cs.onErrorContainer,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 6),
            Icon(Icons.delete_rounded, color: cs.onErrorContainer),
          ],
        ),
      ),
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onClone?.call();
        } else {
          await onDelete?.call();
        }
        return false;
      },
      child: tile,
    );
  }
}
