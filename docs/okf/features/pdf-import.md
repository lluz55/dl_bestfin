---
type: Feature
title: Importação de PDF e Comprovantes (OCR)
description: Parsers de PDF com texto, OCR no dispositivo para fotos, capturas de tela e PDFs escaneados, extrator genérico de comprovante e revisão obrigatória antes de gravar.
tags: [pdf, importação, extrato, comprovante, ocr, mlkit, tesseract]
timestamp: 2026-12-05T00:00:00Z
---

## Responsabilidade

Importa transações de PDFs (com camada de texto ou escaneados) e de imagens de
comprovante (foto, captura de tela), sempre com revisão antes de gravar. Extrato
em OFX/CSV tem fluxo próprio: [[bank-import]].

## Parsers Implementados

| Arquivo | Banco | Tipo de Documento |
|---|---|---|
| `data/parsers/nubank_fatura_parser.dart` | Nubank | Fatura de cartão |
| `data/parsers/nubank_comprovante_parser.dart` | Nubank | Comprovante de transferência |
| `data/parsers/bb_comprovante_parser.dart` | Banco do Brasil | Comprovante |

Todos implementam `PdfBankParser` em `data/parsers/pdf_bank_parser.dart`.

## Fluxo

1. Entrada: PDF (`FilePicker`), foto/galeria (`image_picker`) ou
   compartilhamento de outro app (ver abaixo).
2. **PDF com texto:** `ImportPdfUseCase` tenta os parsers na ordem.
   **PDF escaneado:** páginas sem texto são renderizadas a 1600 px de largura
   (`pdfrx`) e passam pelo OCR — no máximo 10 páginas, com aviso e progresso
   por página.
3. **Imagem:** `ImportImageUseCase` (uma ou várias, falha parcial não derruba
   o lote) → OCR → `ReceiptExtractor`.
4. `PdfReviewScreen`: edição de descrição, valor, data e tipo; campos de baixa
   confiança destacados ("Confira"); selo "Lido por OCR"; conta obrigatória
   para itens de OCR (sem criação automática); duplicatas desmarcadas; categoria
   vinda de regra do usuário ("<categoria> · regra", [[categorization-rules]]).
5. Confirmadas → `CreateTransaction`; o identificador do comprovante vai em
   `notes` (`Comprovante: <id>`), base da detecção de reimportação.

## Extrator de comprovante

`domain/services/receipt_extractor.dart` — genérico, por rótulos e geometria
(não por layout de banco): valor, data/hora, tipo, favorecido/pagador,
instituição, identificador (Pix E2E, autenticação) e confiança por campo.
Valor sem rótulo claro sai marcado como baixa confiança — errar com aviso é
aceitável, errar valor em silêncio não.

## Motores de OCR

| Plataforma | Motor | Disponibilidade |
|---|---|---|
| Android | ML Kit (modelo latino empacotado) | sempre, inclusive em modo avião |
| Linux | `tesseract` (`por`+`eng`) via `TesseractTextRecognizer` | `isAvailable` falso sem o binário (`BESTFIN_TESSERACT` ou PATH); entradas de imagem somem da UI |
| Outras | `UnsupportedTextRecognizer` | só PDF com texto |

O motor do Linux foi escolhido sem a medição comparativa no corpus (§10 da
task 82), que segue pendente das imagens do dono.

## Corpus e captura (task 82, §12)

Fixtures em `test/features/pdf_import/fixtures/receipts/` (`<nome>.json` =
`RecognizedDocument`, `<nome>.expected.json` = campos corretos; ver o README da
pasta). Captura: `bestfin debug ocr-dump <imagem> --out <pasta> --expected`
(tesseract) ou, em build debug do app, "Copiar OCR (debug)" na tela de
importação (ML Kit). `receipt_corpus_test.dart` cobra as metas (valor ≥ 95%,
data ≥ 90%, tipo ≥ 90%, favorecido ≥ 75%, ID ≥ 85%, zero valor errado sem
aviso) a partir de 20 fixtures; abaixo disso fica em `skip`.

## Telas

| Arquivo | Propósito |
|---|---|
| `screens/pdf_import_screen.dart` | Seleção do arquivo PDF |
| `screens/pdf_review_screen.dart` | Revisão das transações extraídas |

## OCR on-device (ML Kit)

Ligado na fase 0 da [task 82](../../tasks/82-ocr-comprovantes-imagem-pdf.md) e
usado só no Android.

| Item | Valor |
|---|---|
| Pacote | `google_mlkit_text_recognition: ^0.16.0` (resolveu 0.16.0) |
| Dependência transitiva | `google_mlkit_commons` 0.12.0 |
| Modelo | **Empacotado** no APK: o plugin declara `com.google.mlkit:text-recognition:16.0.1`, que puxa `text-recognition-bundled-common:17.0.0`. **Não** é a variante `com.google.android.gms:play-services-mlkit-text-recognition` que baixa o modelo. Roda em modo avião. |
| Script/idioma | `TextRecognitionScript.latin` |
| `minSdk` do plugin | 21 — projeto usa `flutter.minSdkVersion` = 24, compatível |
| Entrada | `MlKitTextRecognizer` (`data/ocr/mlkit_text_recognizer.dart`), único arquivo que importa o ML Kit; Linux → `TesseractTextRecognizer`; demais → `UnsupportedTextRecognizer` |
| Limite de imagem | maior lado > **2400 px** é reduzido para 2400 px (PNG temporário, apagado em `finally`); a geometria das linhas é convertida de volta para os pixels da imagem original |
| Ordenação | `sortRecognizedLines` (`domain/services/recognized_line_sorter.dart`), função pura: `top` → `left`, com tolerância de meia altura de linha |
| Logs | nenhum texto, valor, nome ou ID reconhecido é logado (nem `debugPrint`) |

### Permissões e telemetria (verificado sem build)

Inspeção dos POMs e dos `AndroidManifest.xml` dos AARs no cache do Maven
(Google Maven), **sem** compilar o APK:

- O plugin e o AAR do modelo empacotado não declaram permissões próprias.
- `com.google.mlkit:common:18.11.0` (transitivo, escopo `compile`) traz
  `com.google.android.datatransport:transport-backend-cct:2.3.3`, cujo
  manifesto declara `INTERNET` e `ACCESS_NETWORK_STATE`, e
  `transport-runtime:2.2.6`, que declara `ACCESS_NETWORK_STATE`. Também entram
  `firebase-components`/`firebase-encoders` (stack de telemetria do ML Kit).
- `INTERNET` já é declarada pelo app; `ACCESS_NETWORK_STATE` **não** era — é a
  única permissão nova provável no manifesto mesclado. O ML Kit também mescla
  `MlKitInitProvider`, `MlKitComponentDiscoveryService` e os serviços/receivers
  internos do DataTransport (todos `exported=false`).
- **Manifesto mesclado (build debug, 2026-12-05):** `ACCESS_NETWORK_STATE`,
  `CAMERA`, `INTERNET`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`,
  `USE_BIOMETRIC`, `USE_FINGERPRINT`, `VIBRATE` (+ a permissão interna
  `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION`). `ACCESS_NETWORK_STATE` é a que
  vem do ML Kit/DataTransport. **Não verificado:** se a telemetria envia algo
  em runtime. Remover a permissão (`tools:node="remove"`) ou trocar de motor
  é decisão do dono — o `AndroidManifest.xml` não foi alterado para isso.

## Compartilhar para o BestFin (fase 4)

Outro app (banco, galeria, WhatsApp) compartilha imagem ou PDF direto para o
BestFin. **Sem plugin de share-intent**: escolhemos implementar com
`MethodChannel` na `MainActivity` (pouco código, zero dependência nova, sem
risco de incompatibilidade com AGP/Kotlin/NDK).

| Item | Valor |
|---|---|
| Manifesto | `intent-filter` `ACTION_SEND` + `ACTION_SEND_MULTIPLE`, `category.DEFAULT`, `image/*` e `application/pdf`, na `MainActivity` (`launchMode=singleTop`). Nenhuma permissão nova. |
| Canal | `bestfin/share_intake` — `getInitialSharedFiles` (drena os pendentes) e `onSharedFiles` (evento nativo→Dart via `onNewIntent`) |
| Cópia | `ContentResolver` → `cacheDir/shared_intake/shared_<ts>_<n>.<ext>`, em executor de IO; limite de **10** arquivos; mimeTypes fora de imagem/PDF são ignorados; nomes/URIs nunca vão para log |
| Dart | `data/share/shared_content_service.dart` é o único arquivo que fala com o canal; fora do Android → `UnsupportedSharedContentService` (no-op) |
| Decisão de entrada | `domain/services/shared_intake_policy.dart` (pura): onboarding incompleto → **descarta e apaga**; app bloqueado (PIN/biometria) → **aguarda** o desbloqueio; liberado → **navega** para `/pdf-import` com os arquivos |
| Importação | `PdfImportScreen` recebe `SharedImportRequest` no `extra`, processa PDFs por `ImportPdfUseCase` e imagens por `ImportImageUseCase`, e abre a mesma `PdfReviewScreen` |
| Temporários | apagados em `finally` (sucesso, erro ou saída da tela); a `MainActivity` ainda remove restos com mais de 24 h no início da execução |
| Extratos (task 87) | OFX/CSV também são aceitos e normalizados em `application/x-ofx`/`text/csv`; `SharedIntakeRoute` manda um extrato sozinho para `/bank-import` (lote misto: comprovantes primeiro, extratos descartados) |

## Pendências (dependem do dono)

- **Tamanho do APK:** o ML Kit levou o APK universal de 121,3 para 151,5 MiB
  (teto da task: +15 MB). Split por ABI (arm64: 57,9 MiB) ou outro motor é
  decisão do dono.
- Corpus com ≥ 20 comprovantes reais anonimizados e a medição dos motores.
- Verificações manuais em aparelho (modo avião, compartilhar de app fechado e
  aberto, limpeza de temporários) e no Linux.

## Dependências

- [Transações](transactions.md) — transações confirmadas são criadas
- [Categorias](categories.md) — auto-categorização das transações importadas
- [[bank-import]] — extratos OFX/CSV
- [[categorization-rules]] — categoria sugerida na revisão

# Citations

[1] [Task 82 — OCR de comprovantes](../../tasks/82-ocr-comprovantes-imagem-pdf.md)
