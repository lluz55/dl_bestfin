import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/features/sync/presentation/widgets/confirm_identity_change_dialog.dart';

void main() {
  /// Abre o diálogo e devolve um leitor do valor com que ele foi fechado.
  Future<bool? Function()> openDialog(WidgetTester tester) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<bool>(
                context: context,
                builder: (_) => const ConfirmIdentityChangeDialog(),
              );
            },
            child: const Text('abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Trocar a identidade de sincronização?'), findsOneWidget);
    return () => result;
  }

  testWidgets('cancelar não confirma a troca', (tester) async {
    final result = await openDialog(tester);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byType(ConfirmIdentityChangeDialog), findsNothing);
    expect(result(), isFalse);
  });

  testWidgets('confirmar devolve true', (tester) async {
    final result = await openDialog(tester);
    await tester.tap(find.text('Trocar identidade'));
    await tester.pumpAndSettle();
    expect(result(), isTrue);
  });
}
