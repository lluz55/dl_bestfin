import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/recognized_line_sorter.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart'
    as mlkit;

/// Motor de OCR on-device do Android, baseado no Google ML Kit.
///
/// Este é o **único** arquivo do projeto que importa o pacote do ML Kit. O
/// modelo latino vem empacotado no APK (`com.google.mlkit:text-recognition`),
/// então o reconhecimento funciona sem rede e sem Play Services.
class MlKitTextRecognizer implements TextRecognizer {
  MlKitTextRecognizer()
    : _recognizer = mlkit.TextRecognizer(
        script: mlkit.TextRecognitionScript.latin,
      );

  /// Maior lado aceito antes do OCR. Imagens maiores são reduzidas para
  /// manter o tempo de reconhecimento previsível (§11 da task 82).
  static const double maxImageDimension = 2400;

  final mlkit.TextRecognizer _recognizer;
  bool _disposed = false;

  @override
  bool get isAvailable => true;

  @override
  Future<RecognizedDocument> recognizeFile(String path) async {
    _ensureNotDisposed();

    _PreparedImage? prepared;
    try {
      prepared = await _prepareImage(path);
      final inputImage = mlkit.InputImage.fromFilePath(prepared.path);
      final recognized = await _recognizer.processImage(inputImage);

      final lines = <RecognizedLine>[];
      for (final block in recognized.blocks) {
        for (final line in block.lines) {
          final text = line.text.trim();
          if (text.isEmpty) {
            continue;
          }
          final box = line.boundingBox;
          lines.add(
            RecognizedLine(
              text: text,
              top: box.top * prepared.scale,
              left: box.left * prepared.scale,
              width: box.width * prepared.scale,
              height: box.height * prepared.scale,
            ),
          );
        }
      }

      return RecognizedDocument(lines: sortRecognizedLines(lines));
    } on OcrException {
      rethrow;
    } catch (_) {
      // Nunca expor texto reconhecido nem detalhes do plugin na exceção.
      throw const OcrException('Falha ao reconhecer o texto.');
    } finally {
      if (prepared != null) {
        await _deleteTemp(prepared);
      }
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) {
      return;
    }
    _disposed = true;
    await _recognizer.close();
  }

  void _ensureNotDisposed() {
    if (_disposed) {
      throw StateError('MlKitTextRecognizer já foi descartado.');
    }
  }

  /// Decodifica a imagem apenas para medir; se o maior lado passar de
  /// [maxImageDimension], gera um PNG reduzido em diretório temporário.
  ///
  /// Decodificação e codificação rodam no engine (fora da thread de UI); a
  /// imagem original nunca é modificada.
  Future<_PreparedImage> _prepareImage(String path) async {
    final file = File(path);
    if (!await file.exists()) {
      throw const OcrException('Falha ao reconhecer o texto.');
    }

    final bytes = await file.readAsBytes();
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    Directory? tempDirectory;
    var keepTempDirectory = false;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final width = descriptor.width;
      final height = descriptor.height;

      final largestSide = math.max(width, height);
      if (largestSide <= maxImageDimension) {
        return _PreparedImage(path: path, scale: 1, tempDirectory: null);
      }

      final scale = maxImageDimension / largestSide;
      final targetWidth = math.max(1, (width * scale).round());
      final targetHeight = math.max(1, (height * scale).round());

      codec = await descriptor.instantiateCodec(
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      final frame = await codec.getNextFrame();
      image = frame.image;
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) {
        throw const OcrException('Falha ao reconhecer o texto.');
      }

      final tempDirectoryPath = await Directory.systemTemp.createTemp(
        'bestfin_ocr_',
      );
      tempDirectory = tempDirectoryPath;
      final resized = File('${tempDirectoryPath.path}/resized.png');
      await resized.writeAsBytes(
        png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes),
        flush: true,
      );

      keepTempDirectory = true;
      return _PreparedImage(
        path: resized.path,
        scale: width / targetWidth,
        tempDirectory: tempDirectoryPath,
      );
    } on OcrException {
      rethrow;
    } catch (_) {
      throw const OcrException('Falha ao reconhecer o texto.');
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
      final directory = tempDirectory;
      if (!keepTempDirectory && directory != null) {
        // Não deixa temporário para trás se a preparação falhar no meio.
        try {
          await directory.delete(recursive: true);
        } catch (_) {
          // Melhor-esforço de limpeza.
        }
      }
    }
  }

  Future<void> _deleteTemp(_PreparedImage prepared) async {
    final directory = prepared.tempDirectory;
    if (directory == null) {
      return;
    }
    try {
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
    } catch (_) {
      // Limpeza de temporário é melhor-esforço; nunca falhar o OCR por isso.
    }
  }
}

/// Imagem pronta para o OCR e como voltar às coordenadas da imagem original.
class _PreparedImage {
  const _PreparedImage({
    required this.path,
    required this.scale,
    required this.tempDirectory,
  });

  final String path;

  /// Fator para converter pixels da imagem processada nos pixels da imagem de
  /// entrada (`1` quando não houve redução).
  final double scale;

  /// Diretório temporário criado para a imagem reduzida, ou `null` quando a
  /// imagem original foi usada diretamente.
  final Directory? tempDirectory;
}
