import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/shell/responsive_navigation.dart';
import 'package:bestfin/core/theme/breakpoints.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/shared_intake_provider.dart';
import 'package:bestfin/features/sync/domain/models/app_update_info.dart';
import 'package:bestfin/features/sync/presentation/providers/sync_provider.dart';

/// Avisos globais sobrepostos ao app: banner de atualização (topo) e banner de
/// sync/compartilhamento (rodapé).
///
/// Várias telas (ex.: DashboardScreen) têm seu próprio Scaffold aninhado
/// dentro do Scaffold do AppShell. O ScaffoldMessenger sempre exibe o
/// SnackBar no Scaffold atualmente mais interno, então um SnackBar comum
/// nunca fica de forma confiável acima da barra de navegação flutuante.
/// Por isso este aviso é um overlay próprio, renderizado no `builder` do
/// MaterialApp — acima de tudo, imune a qual Scaffold interno está ativo.
///
/// O estado dos banners vive aqui (e não na raiz do app) para que mostrar ou
/// ocultar um banner reconstrua só este overlay, nunca o `MaterialApp.router`.
class AppBannersOverlay extends ConsumerStatefulWidget {
  const AppBannersOverlay({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppBannersOverlay> createState() => _AppBannersOverlayState();
}

class _AppBannersOverlayState extends ConsumerState<AppBannersOverlay> {
  Timer? _syncBannerTimer;
  _SyncBannerData? _syncBanner;

  // True after the user taps [×] on the update banner — hides it for this
  // session but leaves the info stored in SharedPreferences so it reappears
  // on next launch and remains accessible in Settings › Sobre.
  bool _updateBannerDismissedForSession = false;

  void _showSyncBanner({
    required IconData icon,
    required String message,
    bool isError = false,
  }) {
    _syncBannerTimer?.cancel();
    setState(() {
      _syncBanner = _SyncBannerData(
        icon: icon,
        message: message,
        isError: isError,
      );
    });
    _syncBannerTimer = Timer(const Duration(seconds: 4), () {
      if (!mounted) return;
      setState(() => _syncBanner = null);
    });
  }

  @override
  void dispose() {
    _syncBannerTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(peerConnectionsProvider, (_, next) {
      next.whenData((info) {
        _showSyncBanner(
          icon: Icons.devices_rounded,
          message: '${info.deviceName ?? info.platform} se conectou',
        );
      });
    });

    ref.listen(syncBackgroundErrorsProvider, (_, next) {
      next.whenData((message) {
        _showSyncBanner(
          icon: Icons.sync_problem_rounded,
          message: message,
          isError: true,
        );
      });
    });

    // Conteúdo compartilhado descartado (app em onboarding): pede para
    // concluir a configuração sem expor nada do arquivo recebido.
    ref.listen(sharedIntakeNoticeProvider, (_, next) {
      if (next == null) return;
      _showSyncBanner(icon: Icons.ios_share_rounded, message: next.message);
    });

    // Reset session-dismiss when a *new* (different) version arrives so the
    // banner reappears automatically for the new version even in the same session.
    ref.listen(appUpdateProvider, (prev, next) {
      final prevVersion = prev?.value?.version;
      final nextVersion = next.value?.version;
      if (nextVersion != null && nextVersion != prevVersion) {
        if (mounted) setState(() => _updateBannerDismissedForSession = false);
      }
    });

    final update = _updateBannerDismissedForSession
        ? null
        : ref.watch(appUpdateProvider).value;
    final syncBanner = _syncBanner;

    return Stack(
      children: [
        widget.child,
        if (update != null)
          Positioned(
            left: 16,
            right: 16,
            top: MediaQuery.paddingOf(context).top + 8,
            child: _UpdateBanner(
              info: update,
              onDismiss: () =>
                  setState(() => _updateBannerDismissedForSession = true),
              onDownload: () {
                ref.read(appUpdateProvider.notifier).clearUpdate();
              },
            ),
          ),
        if (syncBanner != null)
          Positioned(
            left: 16,
            right: 16,
            // Só o layout compacto (mobile) tem a barra de
            // navegação flutuante por baixo do conteúdo; nos
            // layouts médio/expandido (tablet/desktop) a
            // navegação é lateral, então basta o respiro padrão.
            bottom:
                (Breakpoints.isCompact(context) ? kFloatingNavClearance : 16) +
                MediaQuery.paddingOf(context).bottom,
            child: _SyncBanner(data: syncBanner),
          ),
      ],
    );
  }
}

class _SyncBannerData {
  const _SyncBannerData({
    required this.icon,
    required this.message,
    this.isError = false,
  });

  final IconData icon;
  final String message;
  final bool isError;
}

class _SyncBanner extends StatelessWidget {
  const _SyncBanner({required this.data});

  final _SyncBannerData data;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final bg = data.isError ? cs.errorContainer : cs.surfaceContainerHigh;
    final fg = data.isError ? cs.onErrorContainer : cs.onSurface;
    // Região viva: leitores de tela anunciam o aviso assim que ele aparece.
    return Semantics(
          container: true,
          liveRegion: true,
          child: Material(
            color: bg,
            elevation: 6,
            borderRadius: context.shapes.button,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ExcludeSemantics(child: Icon(data.icon, size: 18, color: fg)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      data.message,
                      style: context.textTheme.bodyMedium?.copyWith(color: fg),
                    ),
                  ),
                ],
              ),
            ),
          ),
        )
        .animate()
        .fadeIn(duration: 200.ms)
        .slideY(
          begin: 0.3,
          end: 0,
          duration: 250.ms,
          curve: Curves.easeOutCubic,
        );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({
    required this.info,
    required this.onDismiss,
    required this.onDownload,
  });

  final AppUpdateInfo info;
  final VoidCallback onDismiss;
  final VoidCallback onDownload;

  Future<void> _launch(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) await launchUrl(uri);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final bg = info.isCritical ? cs.errorContainer : cs.tertiaryContainer;
    final fg = info.isCritical ? cs.onErrorContainer : cs.onTertiaryContainer;
    return Semantics(
          container: true,
          liveRegion: true,
          child: Material(
            color: bg,
            elevation: 6,
            borderRadius: context.shapes.button,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.system_update_rounded,
                      size: 18,
                      color: fg,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Nova versão ${info.version} disponível',
                          style: tt.titleSmall?.copyWith(
                            color: fg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (info.changelog case final log?)
                          Text(
                            log,
                            style: tt.bodySmall?.copyWith(
                              color: fg.withValues(alpha: 0.8),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  if (info.downloadUrl case final url?)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: fg),
                      onPressed: () {
                        onDownload();
                        _launch(url);
                      },
                      child: Text(
                        'Baixar',
                        semanticsLabel: 'Baixar a versão ${info.version}',
                      ),
                    ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, size: 18, color: fg),
                    onPressed: onDismiss,
                    tooltip: 'Ver depois em Configurações › Sobre',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                  ),
                ],
              ),
            ),
          ),
        )
        .animate()
        .fadeIn(duration: 200.ms)
        .slideY(
          begin: -0.3,
          end: 0,
          duration: 250.ms,
          curve: Curves.easeOutCubic,
        );
  }
}
