import 'dart:async';
import 'dart:io';

import 'package:bestfin/features/pdf_import/data/ocr/mlkit_text_recognizer.dart';
import 'package:bestfin/features/pdf_import/data/ocr/tesseract_text_recognizer.dart';
import 'package:bestfin/features/pdf_import/data/ocr/unsupported_text_recognizer.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Motor de OCR usado pelo app.
///
/// No Android usa o ML Kit (modelo latino empacotado, 100% on-device). Nas
/// demais plataformas fica sem motor por enquanto — o motor do Linux é a
/// fase 3 da task 82. Testes sobrescrevem este provider com um fake.
///
/// Provider manual (sem `@riverpod`): `riverpod_generator` está apenas em
/// `dependency_overrides`, então o build_runner não registra o builder de
/// codegen neste projeto.
final textRecognizerProvider = Provider<TextRecognizer>((ref) {
  if (Platform.isAndroid) {
    final recognizer = MlKitTextRecognizer();
    ref.onDispose(() {
      unawaited(recognizer.dispose());
    });
    return recognizer;
  }

  if (Platform.isLinux) {
    final tesseract = TesseractTextRecognizer();
    if (tesseract.isAvailable) return tesseract;
  }

  return const UnsupportedTextRecognizer();
});
