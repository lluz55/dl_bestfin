import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/widgets/animated_chip.dart';
import 'package:bestfin/features/dashboard/domain/dashboard_greeting.dart';
import 'package:bestfin/features/dashboard/presentation/providers/dashboard_provider.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_section_header.dart';

/// Seção "Período" do dashboard: chips que trocam o período dos dados.
///
/// [selectedIndex] vem de quem monta a lista de widgets (lido uma vez lá, fora
/// do loop de construção dos cards).
class DashboardPeriodSection extends ConsumerWidget {
  const DashboardPeriodSection({super.key, required this.selectedIndex});

  final int selectedIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          DashboardSectionHeader(
            title: 'Período',
            cs: context.colorScheme,
            tt: context.textTheme,
          ),
          const SizedBox(height: 12),
          _PeriodChipsRow(
            selectedIndex: selectedIndex,
            onSelect: (i) =>
                ref.read(dashboardPeriodProvider.notifier).select(i),
            filters: kDashboardPeriodLabels,
          ),
        ],
      ),
    );
  }
}

class _PeriodChipsRow extends StatelessWidget {
  const _PeriodChipsRow({
    required this.selectedIndex,
    required this.onSelect,
    required this.filters,
  });

  final int selectedIndex;
  final void Function(int) onSelect;
  final List<String> filters;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: filters.length,
        separatorBuilder: (context, i) => const SizedBox(width: 8),
        itemBuilder: (context, i) => AnimatedChip(
          label: filters[i],
          selected: selectedIndex == i,
          onTap: () => onSelect(i),
          delay: Duration(milliseconds: 200 + i.clamp(0, 4) * 60),
        ),
      ),
    );
  }
}
