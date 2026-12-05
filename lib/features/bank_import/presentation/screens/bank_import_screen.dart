import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/utils/date_formatter.dart';
import 'package:bestfin/core/widgets/account_selector.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/core/widgets/section_header.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_import_row.dart';
import 'package:bestfin/features/bank_import/domain/models/bank_statement.dart';
import 'package:bestfin/features/bank_import/presentation/providers/bank_import_provider.dart';
import 'package:bestfin/features/bank_import/presentation/widgets/csv_mapping_editor.dart';
import 'package:bestfin/features/pdf_import/data/share/shared_content_service.dart';
import 'package:bestfin/features/pdf_import/domain/models/shared_file.dart';

/// Importação de extrato bancário (OFX ou CSV): escolher arquivo → ajustar
/// mapeamento (CSV) → escolher conta/cartão de destino → revisão.
class BankImportScreen extends ConsumerStatefulWidget {
  const BankImportScreen({super.key, this.sharedFile});

  /// Extrato recebido via "Compartilhar para o BestFin": é lido ao abrir a
  /// tela e o temporário é apagado em seguida.
  final SharedFile? sharedFile;

  @override
  ConsumerState<BankImportScreen> createState() => _BankImportScreenState();
}

class _BankImportScreenState extends ConsumerState<BankImportScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final shared = widget.sharedFile;
    if (shared != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_loadShared(shared));
      });
    }
  }

  Future<void> _loadShared(SharedFile shared) async {
    setState(() => _busy = true);
    try {
      final source = File(shared.path);
      if (await source.length() > kBankImportMaxBytes) {
        _showSnack('O arquivo é grande demais (máximo de 5 MB).');
        return;
      }
      final bytes = await source.readAsBytes();
      if (!mounted) return;
      final name = shared.mimeType == kSharedOfxMimeType
          ? 'extrato.ofx'
          : 'extrato.csv';
      ref.read(bankImportProvider.notifier).loadFile(name, bytes);
    } catch (_) {
      if (mounted) _showSnack('Não foi possível ler o arquivo compartilhado.');
    } finally {
      // O conteúdo já está em memória: o temporário não é mais necessário.
      await deleteSharedFiles([shared.path]);
      if (mounted) setState(() => _busy = false);
    }
  }

  static bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _pickFile() async {
    FilePickerResult? result;
    try {
      // No mobile, o filtro por extensão costuma esconder .ofx (tipo MIME
      // desconhecido) — o conteúdo é validado depois de qualquer forma.
      result = await FilePicker.platform.pickFiles(
        type: _isMobile ? FileType.any : FileType.custom,
        allowedExtensions: _isMobile
            ? null
            : const ['ofx', 'qfx', 'csv', 'txt'],
        withData: kIsWeb,
      );
    } catch (_) {
      _showSnack('Não foi possível abrir o seletor de arquivos.');
      return;
    }
    if (result == null || result.files.isEmpty || !mounted) return;
    final file = result.files.single;

    if (file.size > kBankImportMaxBytes) {
      _showSnack('O arquivo é grande demais (máximo de 5 MB).');
      return;
    }

    setState(() => _busy = true);
    try {
      Uint8List? bytes = file.bytes;
      final path = file.path;
      if (bytes == null && path != null) {
        final source = File(path);
        if (await source.length() > kBankImportMaxBytes) {
          _showSnack('O arquivo é grande demais (máximo de 5 MB).');
          return;
        }
        bytes = await source.readAsBytes();
      }
      if (!mounted) return;
      if (bytes == null) {
        _showSnack('Não foi possível ler o arquivo.');
        return;
      }
      ref.read(bankImportProvider.notifier).loadFile(file.name, bytes);
    } catch (_) {
      if (mounted) _showSnack('Não foi possível ler o arquivo.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _goToReview() async {
    setState(() => _busy = true);
    try {
      final ready = await ref.read(bankImportProvider.notifier).prepareReview();
      if (!mounted) return;
      if (!ready) {
        _showSnack('Não há lançamentos para revisar.');
        return;
      }
      final imported = await context.push<bool>('/bank-import/review');
      if (!mounted) return;
      if (imported == true) {
        ref.read(bankImportProvider.notifier).reset();
        if (context.canPop()) context.pop();
      }
    } catch (_) {
      if (mounted) _showSnack('Não foi possível preparar a revisão.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final state = ref.watch(bankImportProvider);
    final parsed = state.parsed;
    final destination = state.destination;
    final canReview =
        !_busy &&
        parsed != null &&
        parsed.entries.isNotEmpty &&
        destination != null;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: const AppPageAppBar(
        title: 'Importar extrato',
        infoDescription:
            'Importe o extrato do seu banco ou cartão em OFX ou CSV. Os '
            'lançamentos passam por uma revisão antes de serem gravados; '
            'duplicatas são detectadas e vêm desmarcadas.',
        infoFeatures: [
          'OFX de conta corrente e de cartão de crédito',
          'CSV com mapeamento de colunas ajustável',
          'Deduplicação por identificador do banco ou conteúdo',
          'Categoria sugerida pelas suas regras e pelo histórico',
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Text(
            'Baixe o extrato no site ou app do banco (formato OFX, "Money" ou '
            'CSV) e selecione o arquivo. Nada é gravado antes da revisão.',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          AppButton(
            label: state.hasFile
                ? 'Escolher outro arquivo'
                : 'Escolher arquivo',
            icon: Icons.upload_file_rounded,
            variant: state.hasFile
                ? AppButtonVariant.outlined
                : AppButtonVariant.primary,
            expanded: true,
            loading: _busy && !state.hasFile,
            onPressed: _busy ? null : _pickFile,
          ),
          if (state.hasFile) ...[
            const SizedBox(height: 16),
            _FileSummaryCard(state: state),
          ],
          if (state.error != null) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.error_outline_rounded, color: cs.error, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    state.error!,
                    style: tt.bodyMedium?.copyWith(color: cs.error),
                  ),
                ),
              ],
            ),
          ],
          if (state.csvTable != null && state.csvMapping != null) ...[
            const SectionHeader(title: 'Colunas do CSV'),
            CsvMappingEditor(
              table: state.csvTable!,
              mapping: state.csvMapping!,
              onChanged: ref.read(bankImportProvider.notifier).updateCsvMapping,
            ),
          ],
          if (state.hasFile) ...[
            const SectionHeader(title: 'Conta ou cartão de destino'),
            AccountSelector(
              selectedAccountId: destination?.accountId,
              selectedCreditCardId: destination?.creditCardId,
              showCreditCards: true,
              showBalance: false,
              hint: 'Selecione a conta ou o cartão',
              onAccountSelected: (account) {
                // Cartão: o seletor chama este callback com a conta vinculada
                // e, em seguida, onCreditCardSelected com o cartão.
                ref
                    .read(bankImportProvider.notifier)
                    .setDestination(
                      account == null
                          ? null
                          : BankImportDestination(accountId: account.id),
                    );
              },
              onCreditCardSelected: (card) {
                if (card == null) return;
                ref
                    .read(bankImportProvider.notifier)
                    .setDestination(
                      BankImportDestination(
                        accountId: card.accountId,
                        creditCardId: card.id,
                      ),
                    );
              },
            ),
            if (parsed != null &&
                parsed.isCreditCard &&
                destination != null &&
                !destination.isCreditCard)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Este arquivo é um extrato de cartão de crédito — confira se '
                  'o destino não deveria ser um cartão.',
                  style: tt.bodySmall?.copyWith(
                    color: context.customColors.warning,
                  ),
                ),
              ),
            const SizedBox(height: 24),
            AppButton(
              label: parsed == null || parsed.entries.isEmpty
                  ? 'Revisar lançamentos'
                  : 'Revisar ${parsed.entries.length} lançamentos',
              icon: Icons.fact_check_outlined,
              expanded: true,
              loading: _busy && state.hasFile,
              onPressed: canReview ? _goToReview : null,
            ),
          ],
        ],
      ),
    );
  }
}

class _FileSummaryCard extends StatelessWidget {
  const _FileSummaryCard({required this.state});

  final BankImportState state;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final parsed = state.parsed;
    final entries = parsed?.entries ?? const <BankStatementEntry>[];

    String? period;
    if (entries.isNotEmpty) {
      var first = entries.first.date;
      var last = entries.first.date;
      for (final entry in entries) {
        if (entry.date.isBefore(first)) first = entry.date;
        if (entry.date.isAfter(last)) last = entry.date;
      }
      period =
          '${DateFormatter.formatDate(first)} a ${DateFormatter.formatDate(last)}';
    }

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.description_outlined, color: cs.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    state.fileName ?? '',
                    style: tt.titleSmall,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (state.format != null)
                  Chip(
                    label: Text(state.format!.label),
                    visualDensity: VisualDensity.compact,
                    side: BorderSide.none,
                  ),
              ],
            ),
            if (parsed != null) ...[
              const SizedBox(height: 8),
              Text(
                [
                  '${entries.length} lançamento(s) válido(s)',
                  ?period,
                  if (parsed.isCreditCard) 'cartão de crédito',
                ].join(' · '),
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (parsed.skippedCount > 0)
                Theme(
                  data: Theme.of(
                    context,
                  ).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: const EdgeInsets.only(bottom: 8),
                    leading: Icon(
                      Icons.warning_amber_rounded,
                      color: context.customColors.warning,
                    ),
                    title: Text(
                      '${parsed.skippedCount} linha(s) ignorada(s)',
                      style: tt.bodyMedium,
                    ),
                    children: [
                      for (final warning in parsed.warnings)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(warning, style: tt.bodySmall),
                          ),
                        ),
                      if (parsed.skippedCount > parsed.warnings.length)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '… e mais '
                            '${parsed.skippedCount - parsed.warnings.length}.',
                            style: tt.bodySmall,
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
