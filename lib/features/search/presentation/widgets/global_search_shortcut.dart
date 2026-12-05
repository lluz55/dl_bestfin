import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/features/search/presentation/screens/global_search_screen.dart';

/// Rota da busca global.
const String kGlobalSearchRoute = '/search';

/// Registra o atalho **Ctrl+K** (ou ⌘K) para abrir a busca global no desktop.
///
/// Autocontido: usa um handler do [HardwareKeyboard] em vez de `Shortcuts`,
/// então funciona mesmo sem nenhum widget focado e com rotas empilhadas por
/// cima do shell. Basta envolver qualquer widget que viva dentro do
/// `GoRouter` durante toda a sessão (o shell principal).
class GlobalSearchShortcut extends StatefulWidget {
  const GlobalSearchShortcut({super.key, required this.child});

  final Widget child;

  static bool get _isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.macOS);

  @override
  State<GlobalSearchShortcut> createState() => _GlobalSearchShortcutState();
}

class _GlobalSearchShortcutState extends State<GlobalSearchShortcut> {
  bool _registered = false;

  @override
  void initState() {
    super.initState();
    if (GlobalSearchShortcut._isDesktop) {
      HardwareKeyboard.instance.addHandler(_handleKey);
      _registered = true;
    }
  }

  @override
  void dispose() {
    if (_registered) HardwareKeyboard.instance.removeHandler(_handleKey);
    super.dispose();
  }

  bool _handleKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.keyK) return false;
    final keyboard = HardwareKeyboard.instance;
    if (!keyboard.isControlPressed && !keyboard.isMetaPressed) return false;
    if (keyboard.isAltPressed || keyboard.isShiftPressed) return false;
    if (!mounted) return false;
    // Já aberta: consome a tecla sem empilhar outra busca.
    if (GlobalSearchScreen.isOpen) return true;
    GoRouter.of(context).push(kGlobalSearchRoute);
    return true;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
