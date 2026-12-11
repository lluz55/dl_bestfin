import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/app_error_state.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/empty_state.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/pdf_import_provider.dart';
import 'package:bestfin/features/pdf_import/presentation/widgets/parsed_transaction_tile.dart';

class PdfReviewScreen extends ConsumerStatefulWidget {
  final List<PdfParsedTransaction> transactions;

  const PdfReviewScreen({super.key, required this.transactions});

  @override
  ConsumerState<PdfReviewScreen> createState() => _PdfReviewScreenState();
}

class _PdfReviewScreenState extends ConsumerState<PdfReviewScreen> {
  String? _selectedAccountId;
  bool _isImporting = false;
  bool _isResolving = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resolveDuplicates();
    });
  }

  /// Resolve duplicatas ao montar a revisão (§7): itens já importados entram
  /// desmarcados e com o aviso "Já importado em dd/MM/yyyy".
  Future<void> _resolveDuplicates() async {
    try {
      final resolved = await ref.read(resolveImportDuplicatesProvider)(
        widget.transactions,
      );
      if (!mounted) return;
      ref.read(pdfImportProvider.notifier).setTransactions(resolved);
    } catch (_) {
      if (!mounted) return;
      ref.read(pdfImportProvider.notifier).setTransactions(widget.transactions);
    } finally {
      if (mounted) setState(() => _isResolving = false);
    }
  }

  Future<void> _handleConfirm(
    List<PdfParsedTransaction> list,
    List<Account> accounts,
  ) async {
    final selected = list.where((t) => t.selected).toList();
    if (selected.isEmpty) {
      _showSnack('Selecione ao menos uma transação.', error: true);
      return;
    }

    final hasOcr = list.any((t) => t.origin == ImportOrigin.ocr);
    final autoAccount = hasOcr
        ? _findAccountByInstitution(accounts, _institutionOf(list))
        : null;

    String accountId = _selectedAccountId ?? autoAccount?.id ?? '';
    if (accountId.isEmpty) {
      if (hasOcr) {
        // Importação por OCR nunca cria conta.
        _showSnack('Escolha a conta de destino para importar.', error: true);
        return;
      }
      // PDFs com camada de texto mantêm o comportamento anterior de resolver
      // ou criar a conta pelo nome da instituição.
      final institutionName = selected.first.accountName;
      final db = ref.read(databaseProvider);
      accountId = await resolveOrCreateAccount(db, accounts, institutionName);
    }

    setState(() => _isImporting = true);
    try {
      final count = await ref
          .read(pdfImportProvider.notifier)
          .commitImport(accountId);
      if (!mounted) return;
      ref.read(pdfImportProvider.notifier).reset();
      _showSnack('$count transações importadas com sucesso!');
      context.pop();
    } catch (e) {
      if (!mounted) return;
      _showSnack('Erro ao importar: $e', error: true);
    } finally {
      if (mounted) setState(() => _isImporting = false);
    }
  }

  void _showSnack(String msg, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error
            ? context.colorScheme.error
            : context.customColors.income,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  /// Instituição detectada nos itens OCR (ou no primeiro item da revisão).
  static String _institutionOf(List<PdfParsedTransaction> list) {
    final ocrItems = list
        .where((t) => t.origin == ImportOrigin.ocr)
        .toList(growable: false);
    final candidates = ocrItems.isNotEmpty ? ocrItems : list;
    for (final transaction in candidates) {
      final institution = transaction.institution.trim();
      if (institution.isNotEmpty) return institution;
    }
    for (final transaction in candidates) {
      final accountName = transaction.accountName.trim();
      if (accountName.isNotEmpty) return accountName;
    }
    return '';
  }

  /// Conta existente cujo nome contém a instituição detectada (sem caixa nem
  /// acento). Usada apenas para a opção "Auto"; nunca cria conta.
  static Account? _findAccountByInstitution(
    List<Account> accounts,
    String institution,
  ) {
    final target = _normalize(institution);
    if (target.isEmpty) return null;
    for (final account in accounts) {
      if (_normalize(account.name).contains(target)) return account;
    }
    return null;
  }

  static String _normalize(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp('[áàâãä]'), 'a')
        .replaceAll(RegExp('[éèêë]'), 'e')
        .replaceAll(RegExp('[íìîï]'), 'i')
        .replaceAll(RegExp('[óòôõö]'), 'o')
        .replaceAll(RegExp('[úùûü]'), 'u')
        .replaceAll('ç', 'c')
        .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final importState = ref.watch(pdfImportProvider);
    final accountsAsync = ref.watch(pdfImportAccountsProvider);

    final list = importState.value ?? widget.transactions;
    final selectedCount = list.where((t) => t.selected).length;
    final selectable = list.where((t) => t.amountCents > 0).toList();
    final allSelected =
        selectable.isNotEmpty && selectable.every((t) => t.selected);

    final hasOcr = list.any((t) => t.origin == ImportOrigin.ocr);
    final detectedInstitution = _institutionOf(list);
    final accounts = accountsAsync.value ?? const <Account>[];
    final autoAccount = hasOcr
        ? _findAccountByInstitution(accounts, detectedInstitution)
        : null;
    final requiresAccount = hasOcr && autoAccount == null;
    final needsAccountChoice = requiresAccount && _selectedAccountId == null;
    final canConfirm =
        !_isImporting &&
        !_isResolving &&
        selectedCount > 0 &&
        !needsAccountChoice;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppPageAppBar(
        title: 'Revisar Transações',
        infoDescription:
            'Revise e confirme os dados extraídos do PDF ou do comprovante '
            'antes de importar as transações para o aplicativo. Selecione '
            'quais transações deseja importar.',
        infoFeatures: const [
          'Revisão de dados extraídos',
          'Edição de valor, data e tipo',
          'Aviso de comprovantes já importados',
          'Confirmação antes de importar',
        ],
        actions: [
          TextButton(
            onPressed: list.isEmpty
                ? null
                : () => ref
                      .read(pdfImportProvider.notifier)
                      .setAllSelected(!allSelected),
            child: Text(
              allSelected ? 'Desmarcar tudo' : 'Marcar tudo',
              style: TextStyle(color: cs.primary),
            ),
          ),
        ],
      ),
      body: accountsAsync.when(
        loading: () => const Center(child: AppLoadingIndicator()),
        error: (e, stackTrace) => AppErrorState(
          error: e,
          stackTrace: stackTrace,
          onRetry: () => ref.invalidate(pdfImportAccountsProvider),
        ),
        data: (accounts) {
          return Column(
            children: [
              // Account selector
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.account_balance_wallet_rounded,
                      color: cs.primary,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Conta destino',
                      style: tt.labelLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: _selectedAccountId,
                          hint: Text(
                            requiresAccount
                                ? 'Selecione uma conta'
                                : 'Auto '
                                      '(${autoAccount?.name ?? (detectedInstitution.isEmpty ? 'Detectar' : detectedInstitution)})',
                            style: tt.bodySmall?.copyWith(
                              color: requiresAccount
                                  ? context.customColors.warning
                                  : cs.onSurfaceVariant,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                          isExpanded: true,
                          borderRadius: BorderRadius.circular(12),
                          items: accounts.map((a) {
                            return DropdownMenuItem<String>(
                              value: a.id,
                              child: Text(
                                a.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (v) =>
                              setState(() => _selectedAccountId = v),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (needsAccountChoice)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 16,
                        color: context.customColors.warning,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Escolha a conta de destino para importar '
                          'comprovantes.',
                          style: tt.labelMedium?.copyWith(
                            color: context.customColors.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 1),

              // Summary chip
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: Row(
                  children: [
                    Chip(
                      avatar: Icon(
                        Icons.check_circle_outline_rounded,
                        size: 16,
                        color: cs.primary,
                      ),
                      label: Text(
                        '$selectedCount de ${list.length} selecionadas',
                        style: tt.labelMedium,
                      ),
                      backgroundColor: cs.primaryContainer.withValues(
                        alpha: 0.4,
                      ),
                      side: BorderSide.none,
                    ),
                  ],
                ),
              ),

              // Transaction list
              Expanded(
                child: _isResolving
                    ? const Center(child: AppLoadingIndicator())
                    : list.isEmpty
                    ? const EmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'Nenhuma transação encontrada',
                        description:
                            'Nenhuma transação corresponde ao filtro selecionado.',
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 100),
                        itemCount: list.length,
                        itemBuilder: (_, i) {
                          return ParsedTransactionTile(
                            transaction: list[i],
                            index: i,
                            onToggle: (_) => ref
                                .read(pdfImportProvider.notifier)
                                .toggleSelection(i),
                            onDescriptionChanged: (desc) => ref
                                .read(pdfImportProvider.notifier)
                                .updateDescription(i, desc),
                            onAmountChanged: (cents) => ref
                                .read(pdfImportProvider.notifier)
                                .updateAmount(i, cents),
                            onDateChanged: (date) => ref
                                .read(pdfImportProvider.notifier)
                                .updateDate(i, date),
                            onTypeChanged: (type) => ref
                                .read(pdfImportProvider.notifier)
                                .updateType(i, type),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: AppButton(
            label: _isImporting
                ? 'Importando...'
                : 'Importar $selectedCount transações',
            icon: Icons.download_done_rounded,
            expanded: true,
            loading: _isImporting,
            onPressed: canConfirm
                ? () async {
                    final list =
                        ref.read(pdfImportProvider).value ??
                        widget.transactions;
                    final accounts =
                        ref.read(pdfImportAccountsProvider).value ?? [];
                    await _handleConfirm(list, accounts);
                  }
                : null,
          ),
        ),
      ),
    );
  }
}
