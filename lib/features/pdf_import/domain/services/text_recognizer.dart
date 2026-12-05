import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';

/// Falha do motor de OCR.
class OcrException implements Exception {
  const OcrException(this.message);

  final String message;

  @override
  String toString() => 'OcrException: $message';
}

/// Motor de reconhecimento de texto, independente de implementação.
abstract class TextRecognizer {
  /// true se há motor nesta plataforma. A UI usa isso para mostrar/esconder
  /// as entradas de imagem.
  bool get isAvailable;

  /// Reconhece o texto de um arquivo de imagem (jpg/png/webp/heic conforme o
  /// motor). Lança [OcrException] em falha do motor.
  Future<RecognizedDocument> recognizeFile(String path);

  Future<void> dispose();
}
