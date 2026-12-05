import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:bestfin/core/widgets/app_button.dart';
import 'package:bestfin/core/widgets/loading_indicator.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:file_picker/file_picker.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:bestfin/core/extensions/context_extensions.dart';
import 'package:bestfin/core/theme/color_schemes.dart';
import 'package:bestfin/core/widgets/app_page_appbar.dart';
import 'package:bestfin/features/pdf_import/data/share/shared_content_service.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/shared_file.dart';
import 'package:bestfin/features/pdf_import/domain/usecases/import_image_usecase.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/pdf_import_provider.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/text_recognizer_provider.dart';

class PdfImportScreen extends ConsumerStatefulWidget {
  const PdfImportScreen({super.key, this.sharedRequest});

  /// Arquivos recebidos por "Compartilhar para o BestFin". Quando presente, a
  /// tela já abre processando esses arquivos, sem pedir para escolher de novo.
  final SharedImportRequest? sharedRequest;

  @override
  ConsumerState<PdfImportScreen> createState() => _PdfImportScreenState();
}

class _PdfImportScreenState extends ConsumerState<PdfImportScreen> {
  bool _isLoading = false;
  String _statusMessage = '';

  @override
  void initState() {
    super.initState();
    final sharedRequest = widget.sharedRequest;
    if (sharedRequest != null && !sharedRequest.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _importSharedFiles(sharedRequest);
      });
    }
  }

  Future<void> _pickAndParse() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
      withData: kIsWeb,
    );
    if (result == null) return;

    setState(() {
      _isLoading = true;
      _statusMessage = 'Lendo PDF…';
    });

    try {
      Uint8List bytes;
      if (kIsWeb || result.files.single.bytes != null) {
        bytes = result.files.single.bytes!;
      } else {
        bytes = await File(result.files.single.path!).readAsBytes();
      }

      if (!mounted) return;
      setState(() => _statusMessage = 'Extraindo dados…');

      final useCase = ref.read(importPdfUseCaseProvider);
      final importResult = await useCase.parse(
        bytes,
        onProgress: (message) {
          if (!mounted) return;
          setState(() => _statusMessage = message);
        },
      );

      if (!mounted) return;
      if (importResult.warningMessage != null) {
        _showSnack(importResult.warningMessage!, warning: true);
      }
      await context.push(
        '/pdf-import/review',
        extra: importResult.transactions,
      );
    } on FormatException catch (e) {
      _showSnack(e.message, error: true);
    } catch (e) {
      _showSnack('Erro ao processar PDF: $e', error: true);
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = '';
        });
      }
    }
  }

  /// Ferramenta de captura do corpus (tarefa 82, §12), só em build debug:
  /// roda o OCR numa imagem e copia o `RecognizedDocument` em JSON — o mesmo
  /// formato de `bestfin debug ocr-dump`. Nada é gravado nem enviado.
  Future<void> _copyOcrJson() async {
    final XFile? image;
    try {
      image = await ImagePicker().pickImage(source: ImageSource.gallery);
    } catch (_) {
      _showSnack('Não foi possível abrir a galeria.', error: true);
      return;
    }
    if (image == null) return;
    try {
      final document = await ref
          .read(textRecognizerProvider)
          .recognizeFile(image.path);
      final json = const JsonEncoder.withIndent(
        '  ',
      ).convert(document.toJson());
      await Clipboard.setData(ClipboardData(text: json));
      if (!mounted) return;
      _showSnack(
        'JSON do OCR copiado (${document.lines.length} linhas). '
        'Anonimize antes de versionar.',
      );
    } catch (_) {
      if (mounted) _showSnack('Falha no OCR.', error: true);
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    List<XFile> files;
    try {
      if (source == ImageSource.camera) {
        final photo = await picker.pickImage(
          source: ImageSource.camera,
          imageQuality: 90,
          maxWidth: 2400,
        );
        files = photo == null ? [] : [photo];
      } else {
        files = await picker.pickMultiImage(imageQuality: 90, maxWidth: 2400);
      }
    } catch (_) {
      _showSnack('Não foi possível abrir a câmera ou a galeria.', error: true);
      return;
    }
    if (files.isEmpty) return;

    final paths = [for (final file in files) file.path];
    ImportImageResult? result;

    setState(() {
      _isLoading = true;
      _statusMessage = 'Lendo imagem…';
    });

    try {
      // Deixa a mensagem de progresso aparecer antes do trabalho pesado.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      setState(() => _statusMessage = 'Reconhecendo texto…');

      final useCase = ImportImageUseCase(
        recognizer: ref.read(textRecognizerProvider),
      );
      result = await useCase(paths);

      if (!mounted) return;
      setState(() => _statusMessage = 'Extraindo dados…');
      await WidgetsBinding.instance.endOfFrame;
    } catch (_) {
      _showSnack('Falha ao reconhecer o texto. Tente novamente.', error: true);
    } finally {
      await _deleteTempFiles(paths);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = '';
        });
      }
    }

    if (!mounted || result == null) return;
    if (result.transactions.isEmpty) {
      final parts = <String>[
        if (result.hasFailures) result.warningMessage!,
        if (result.failures.isNotEmpty) result.failures.first.message,
      ];
      _showSnack(
        parts.isEmpty
            ? 'Não foi possível reconhecer a imagem.'
            : parts.join(' '),
        warning: true,
      );
      return;
    }
    if (result.hasFailures) {
      _showSnack(result.warningMessage!, warning: true);
    }
    await context.push('/pdf-import/review', extra: result.transactions);
  }

  /// Processa os arquivos recebidos por "Compartilhar para o BestFin",
  /// reutilizando os mesmos use cases das entradas manuais e a mesma revisão.
  ///
  /// Os temporários copiados do compartilhamento são apagados sempre — sucesso,
  /// erro ou saída da tela. Nada do conteúdo vai para log.
  Future<void> _importSharedFiles(SharedImportRequest request) async {
    if (_isLoading) {
      await deleteSharedFiles(request.allPaths);
      return;
    }

    setState(() {
      _isLoading = true;
      _statusMessage = 'Lendo arquivos compartilhados…';
    });

    final transactions = <PdfParsedTransaction>[];
    final messages = <String>[];

    try {
      for (final path in request.pdfPaths) {
        if (!mounted) return;
        setState(() => _statusMessage = 'Extraindo dados…');
        try {
          final bytes = await File(path).readAsBytes();
          final importResult = await ref
              .read(importPdfUseCaseProvider)
              .parse(
                bytes,
                onProgress: (message) {
                  if (!mounted) return;
                  setState(() => _statusMessage = message);
                },
              );
          transactions.addAll(importResult.transactions);
          if (importResult.warningMessage case final warning?) {
            messages.add(warning);
          }
        } on FormatException catch (error) {
          messages.add(error.message);
        } catch (_) {
          messages.add('Não foi possível ler o PDF compartilhado.');
        }
      }

      final imagePaths = request.imagePaths;
      if (imagePaths.isNotEmpty && mounted) {
        setState(() => _statusMessage = 'Reconhecendo texto…');
        try {
          final result = await ImportImageUseCase(
            recognizer: ref.read(textRecognizerProvider),
          )(imagePaths);
          transactions.addAll(result.transactions);
          if (result.warningMessage case final warning?) {
            messages.add(warning);
          }
          if (result.failures.isNotEmpty) {
            messages.add(result.failures.first.message);
          }
        } catch (_) {
          messages.add('Falha ao reconhecer o texto. Tente novamente.');
        }
      }
    } finally {
      await deleteSharedFiles(request.allPaths);
      if (mounted) {
        setState(() {
          _isLoading = false;
          _statusMessage = '';
        });
      }
    }

    if (!mounted) return;
    if (transactions.isEmpty) {
      _showSnack(
        messages.isEmpty
            ? 'Não foi possível importar o conteúdo compartilhado.'
            : messages.join(' '),
        warning: true,
      );
      return;
    }
    if (messages.isNotEmpty) {
      _showSnack(messages.join(' '), warning: true);
    }
    await context.push('/pdf-import/review', extra: transactions);
  }

  /// Imagens escolhidas ficam em diretório temporário do plugin; apaga depois
  /// de extrair os dados.
  Future<void> _deleteTempFiles(List<String> paths) async {
    if (kIsWeb) return;
    for (final path in paths) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Falha ao apagar temporário não deve interromper a importação.
      }
    }
  }

  void _showSnack(String msg, {bool error = false, bool warning = false}) {
    final cs = Theme.of(context).colorScheme;
    final custom = Theme.of(context).extension<CustomColors>();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error
            ? cs.error
            : warning
            ? (custom?.warning ?? cs.tertiary)
            : (custom?.income ?? cs.primary),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final tt = context.textTheme;
    final ocrAvailable = ref.watch(textRecognizerProvider).isAvailable;

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppPageAppBar(
        title: 'Importar PDF ou comprovante',
        infoDescription:
            'Importe extratos e faturas em PDF ou comprovantes por foto e '
            'captura de tela. O app extrai os dados e você revisa antes de '
            'importar.',
        infoFeatures: [
          'Suporte a Nubank, Banco do Brasil e outros',
          'Extração automática de dados',
          'Revisão antes de importar',
          if (ocrAvailable) 'Comprovantes por foto ou captura de tela (OCR)',
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 24),

              // Icon banner
              Center(
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Icon(
                    ocrAvailable
                        ? Icons.document_scanner_rounded
                        : Icons.picture_as_pdf_rounded,
                    size: 48,
                    color: cs.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 24),

              Text(
                'Importar PDF ou comprovante',
                textAlign: TextAlign.center,
                style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Text(
                'Selecione uma fatura, um comprovante em PDF ou envie a foto '
                'de um comprovante para importar as transações '
                'automaticamente.',
                textAlign: TextAlign.center,
                style: tt.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 32),

              // Supported formats
              _SupportedFormatCard(
                cs: cs,
                tt: tt,
                showReceiptImage: ocrAvailable,
              ),
              const SizedBox(height: 32),

              // Loading state or pick buttons
              if (_isLoading) ...[
                const Center(child: AppLoadingIndicator()),
                const SizedBox(height: 16),
                Text(
                  _statusMessage,
                  textAlign: TextAlign.center,
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ] else ...[
                if (ocrAvailable) ...[
                  AppButton(
                    label: 'Tirar foto',
                    icon: Icons.photo_camera_rounded,
                    expanded: true,
                    onPressed: () => _pickImage(ImageSource.camera),
                  ),
                  const SizedBox(height: 12),
                  AppButton(
                    label: 'Escolher imagem',
                    icon: Icons.photo_library_rounded,
                    variant: AppButtonVariant.tonal,
                    expanded: true,
                    onPressed: () => _pickImage(ImageSource.gallery),
                  ),
                  const SizedBox(height: 12),
                ],
                AppButton(
                  label: 'Selecionar PDF',
                  icon: Icons.upload_file_rounded,
                  variant: ocrAvailable
                      ? AppButtonVariant.outlined
                      : AppButtonVariant.primary,
                  expanded: true,
                  onPressed: _pickAndParse,
                ),
                const SizedBox(height: 12),
                // Extrato em OFX/CSV tem fluxo próprio (task 87): dados
                // estruturados, sem OCR, com deduplicação por FITID/hash.
                TextButton.icon(
                  key: const Key('pdf-import-bank-statement'),
                  icon: const Icon(Icons.table_view_rounded),
                  label: const Text('Tem o extrato em OFX ou CSV?'),
                  onPressed: () => context.push('/bank-import'),
                ),
                if (kDebugMode && ocrAvailable)
                  TextButton.icon(
                    key: const Key('pdf-import-copy-ocr-debug'),
                    icon: const Icon(Icons.bug_report_outlined),
                    label: const Text('Copiar OCR (debug)'),
                    onPressed: _copyOcrJson,
                  ),
              ],

              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

class _SupportedFormatCard extends StatelessWidget {
  final ColorScheme cs;
  final TextTheme tt;
  final bool showReceiptImage;

  const _SupportedFormatCard({
    required this.cs,
    required this.tt,
    required this.showReceiptImage,
  });

  @override
  Widget build(BuildContext context) {
    final warning =
        Theme.of(context).extension<CustomColors>()?.warning ?? cs.tertiary;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Formatos suportados',
            style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          if (showReceiptImage) ...[
            _FormatRow(
              icon: Icons.document_scanner_rounded,
              color: cs.tertiary,
              label: 'Comprovantes (foto ou captura de tela) — qualquer banco',
              detail: 'Reconhecimento de texto no aparelho',
              cs: cs,
              tt: tt,
            ),
            const SizedBox(height: 8),
          ],
          _FormatRow(
            icon: Icons.credit_card_rounded,
            color: cs.primary,
            label: 'Nubank Fatura',
            detail: 'Fatura mensal do cartão de crédito',
            cs: cs,
            tt: tt,
          ),
          const SizedBox(height: 8),
          _FormatRow(
            icon: Icons.pix_rounded,
            color: cs.primary,
            label: 'Nubank Comprovante / Pix',
            detail: 'Recibos de Pix e transferências',
            cs: cs,
            tt: tt,
          ),
          const SizedBox(height: 8),
          _FormatRow(
            icon: Icons.account_balance_rounded,
            color: warning,
            label: 'Banco do Brasil Comprovante',
            detail: 'Comprovantes de Pix e transferências',
            cs: cs,
            tt: tt,
          ),
        ],
      ),
    );
  }
}

class _FormatRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String detail;
  final ColorScheme cs;
  final TextTheme tt;

  const _FormatRow({
    required this.icon,
    required this.color,
    required this.label,
    required this.detail,
    required this.cs,
    required this.tt,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: tt.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                detail,
                style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Icon(Icons.check_circle_rounded, size: 18, color: color),
      ],
    );
  }
}
