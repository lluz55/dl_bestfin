import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/providers/user_profile_provider.dart';
import 'package:bestfin/core/widgets/profile_avatar.dart';
import 'package:bestfin/features/dashboard/presentation/providers/dashboard_sync_indicator_provider.dart';

/// Cabeçalho fixo (pinned) do dashboard: marca/foto, indicador de sync,
/// saudação que some ao rolar e as ações de ocultar valores, info e
/// personalizar.
class DashboardHeaderDelegate extends SliverPersistentHeaderDelegate {
  const DashboardHeaderDelegate({
    required this.cs,
    required this.tt,
    required this.greeting,
    required this.profile,
    required this.hidden,
    required this.syncIndicator,
    required this.isReloading,
    required this.onToggleHidden,
    required this.onCustomize,
    required this.onShowInfo,
    required this.showHeaderIcon,
    this.onSyncErrorTap,
    this.customizeKey,
    this.topInset = 0,
  });

  final ColorScheme cs;
  final TextTheme tt;
  final String greeting;
  final UserProfile profile;
  final bool hidden;
  final DashboardSyncIndicator syncIndicator;

  /// Dados sendo recarregados com os anteriores ainda na tela (troca de
  /// período): mostra uma barra de progresso fina no lugar do divisor.
  final bool isReloading;
  final VoidCallback onToggleHidden;
  final VoidCallback onCustomize;
  final VoidCallback onShowInfo;
  final VoidCallback? onSyncErrorTap;
  final GlobalKey? customizeKey;
  final bool showHeaderIcon;

  /// Altura da barra de status: o header fica pinned no topo de um Scaffold
  /// sem AppBar (edge-to-edge), então reserva esse espaço.
  final double topInset;

  @override
  double get maxExtent => 96.0 + topInset;

  @override
  double get minExtent => 56.0 + topInset;

  @override
  bool shouldRebuild(DashboardHeaderDelegate old) =>
      old.greeting != greeting ||
      old.profile.photoPath != profile.photoPath ||
      old.hidden != hidden ||
      old.showHeaderIcon != showHeaderIcon ||
      old.syncIndicator != syncIndicator ||
      old.isReloading != isReloading ||
      old.cs != cs ||
      old.topInset != topInset ||
      old.showHeaderIcon != showHeaderIcon;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final t = (shrinkOffset / (maxExtent - minExtent)).clamp(0.0, 1.0);
    final subtitleOpacity = (1.0 - t / 0.7).clamp(0.0, 1.0);
    final showDivider = t > 0.5;

    return Material(
      color: cs.surface,
      child: Column(
        children: [
          SizedBox(height: topInset),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            // A foto do usuário substitui o ícone do app e
                            // aparece mesmo quando a sidebar já mostra a
                            // marca (showHeaderIcon false) — é identidade do
                            // usuário, não branding.
                            if (profile.hasPhoto) ...[
                              ProfileAvatar(profile: profile, radius: 14),
                              const SizedBox(width: 8),
                            ] else if (showHeaderIcon) ...[
                              Container(
                                width: 28,
                                height: 28,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [cs.primary, cs.secondary],
                                  ),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: const Icon(
                                  Icons.account_balance_wallet_rounded,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Text(
                              'BestFin',
                              style: TextStyle.lerp(
                                tt.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                                tt.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: cs.onSurface,
                                ),
                                t,
                              ),
                            ),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 200),
                              transitionBuilder: (child, animation) =>
                                  FadeTransition(
                                    opacity: animation,
                                    child: child,
                                  ),
                              child: switch (syncIndicator) {
                                DashboardSyncIndicator.syncing => Padding(
                                  key: const ValueKey('syncing'),
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Semantics(
                                    label: 'Sincronizando',
                                    child:
                                        Icon(
                                              Icons.sync_rounded,
                                              size: 14,
                                              color: cs.primary.withValues(
                                                alpha: 0.7,
                                              ),
                                            )
                                            .animate(onPlay: (c) => c.repeat())
                                            .rotate(duration: 1200.ms),
                                  ),
                                ),
                                DashboardSyncIndicator.success => Padding(
                                  key: const ValueKey('success'),
                                  padding: const EdgeInsets.only(left: 6),
                                  child: Icon(
                                    Icons.check_circle_outline_rounded,
                                    size: 14,
                                    color: cs.primary,
                                    semanticLabel: 'Sincronizado',
                                  ),
                                ),
                                DashboardSyncIndicator.error => Padding(
                                  key: const ValueKey('error'),
                                  padding: const EdgeInsets.only(left: 4),
                                  child: Tooltip(
                                    message:
                                        'Erro ao sincronizar — ver detalhes',
                                    child: InkWell(
                                      onTap: onSyncErrorTap,
                                      customBorder: const CircleBorder(),
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Icon(
                                          Icons.error_outline_rounded,
                                          size: 14,
                                          color: cs.error,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                DashboardSyncIndicator.none =>
                                  const SizedBox.shrink(key: ValueKey('idle')),
                              },
                            ),
                          ],
                        ),
                        if (subtitleOpacity > 0.01)
                          Opacity(
                            opacity: subtitleOpacity,
                            child: Text(
                              greeting,
                              style: tt.labelMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Busca global (task 85) — no desktop também abre com Ctrl+K.
                  _TonalIconButton(
                    key: const Key('dashboard-search'),
                    icon: const Icon(Icons.search_rounded, size: 18),
                    tooltip: 'Buscar',
                    onPressed: () => context.push('/search'),
                    cs: cs,
                  ),
                  const SizedBox(width: 6),
                  _TonalIconButton(
                    icon: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      transitionBuilder: (child, animation) =>
                          ScaleTransition(scale: animation, child: child),
                      child: Icon(
                        hidden
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        key: ValueKey(hidden),
                        size: 18,
                      ),
                    ),
                    tooltip: hidden ? 'Mostrar valores' : 'Ocultar valores',
                    onPressed: onToggleHidden,
                    cs: cs,
                  ),
                  const SizedBox(width: 6),
                  _TonalIconButton(
                    icon: const Icon(Icons.info_outline_rounded, size: 18),
                    tooltip: 'Sobre esta tela',
                    onPressed: onShowInfo,
                    cs: cs,
                  ),
                  const SizedBox(width: 6),
                  _TonalIconButton(
                    key: customizeKey,
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    tooltip: 'Personalizar página inicial',
                    onPressed: onCustomize,
                    cs: cs,
                  ),
                  const SizedBox(width: 4),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 2,
            child: isReloading
                ? Semantics(
                    label: 'Atualizando dados do período',
                    liveRegion: true,
                    child: LinearProgressIndicator(
                      minHeight: 2,
                      color: cs.primary,
                      backgroundColor: cs.surfaceContainerHighest,
                    ),
                  )
                : AnimatedOpacity(
                    duration: const Duration(milliseconds: 100),
                    opacity: showDivider ? 1.0 : 0.0,
                    child: Divider(
                      height: 2,
                      thickness: 1,
                      color: cs.outlineVariant.withValues(alpha: 0.6),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _TonalIconButton extends StatelessWidget {
  const _TonalIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    required this.cs,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback onPressed;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final radius = context.shapes.chip;
    // Botão só-ícone: o Tooltip cuida do hover/long-press e o Semantics dá
    // papel de botão + rótulo ao leitor de tela (sem duplicar o texto).
    return Semantics(
      button: true,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest,
              borderRadius: radius,
            ),
            child: Center(child: ExcludeSemantics(child: icon)),
          ),
        ),
      ),
    );
  }
}
