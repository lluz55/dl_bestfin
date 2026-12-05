import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/utils/adaptive_modal.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/features/dashboard/presentation/providers/shortcuts_provider.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/dashboard_section_header.dart';
import 'package:bestfin/features/dashboard/presentation/widgets/shortcuts_edit_sheet.dart';

/// Seção "Ações rápidas" do dashboard: título com "Editar" + atalhos.
class DashboardShortcutsSection extends StatelessWidget {
  const DashboardShortcutsSection({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          DashboardSectionHeader(
            title: 'Ações rápidas',
            actionLabel: 'Editar',
            onAction: () {
              showAdaptiveModal(
                context: context,
                builder: (context) => const ShortcutsEditSheet(),
              );
            },
            cs: context.colorScheme,
            tt: context.textTheme,
          ),
          const SizedBox(height: 12),
          const _ShortcutsRow(),
        ],
      ),
    );
  }
}

class _ShortcutsRow extends ConsumerWidget {
  const _ShortcutsRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final shortcutsAsync = ref.watch(shortcutsProvider);

    return shortcutsAsync.when(
      data: (shortcuts) {
        if (shortcuts.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: shortcuts.map((shortcut) {
              final color = shortcut.getColor(cs);
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Material(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      onTap: () => context.push(shortcut.route),
                      borderRadius: BorderRadius.circular(16),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                shortcut.icon,
                                size: 20,
                                color: color,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              shortcut.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.labelSmall?.copyWith(
                                color: cs.onSurface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        );
      },
      loading: () => const Center(child: AppLoadingIndicator()),
      error: (e, s) => const SizedBox.shrink(),
    );
  }
}
