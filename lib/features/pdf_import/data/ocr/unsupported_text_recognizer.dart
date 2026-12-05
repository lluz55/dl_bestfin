import 'package:bestfin/features/pdf_import/domain/models/recognized_document.dart';
import 'package:bestfin/features/pdf_import/domain/services/text_recognizer.dart';

/// Motor de OCR indisponível nesta plataforma.
///
/// Usado onde não há reconhecimento de texto implementado ainda (Linux, iOS,
/// desktop). A UI esconde as entradas de imagem quando [isAvailable] é false.
class UnsupportedTextRecognizer implements TextRecognizer {
  const UnsupportedTextRecognizer();

  @override
  bool get isAvailable => false;

  @override
  Future<RecognizedDocument> recognizeFile(String path) async {
    throw const OcrException(
      'O reconhecimento de texto não está disponível nesta plataforma.',
    );
  }

  @override
  Future<void> dispose() async {}
}
