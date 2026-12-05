---
type: Feature
title: Importação de Extratos PDF
description: Parsers de extratos bancários em PDF com revisão antes de confirmar as transações.
tags: [pdf, importação, extrato, nubank, bb, parser]
timestamp: 2026-11-10T00:00:00Z
---

## Responsabilidade

Permite importar extratos bancários em PDF, extraindo transações automaticamente para revisão e confirmação.

## Parsers Implementados

| Arquivo | Banco | Tipo de Documento |
|---|---|---|
| `data/parsers/nubank_fatura_parser.dart` | Nubank | Fatura de cartão |
| `data/parsers/nubank_comprovante_parser.dart` | Nubank | Comprovante de transferência |
| `data/parsers/bb_comprovante_parser.dart` | Banco do Brasil | Comprovante |

Todos implementam `PdfBankParser` em `data/parsers/pdf_bank_parser.dart`.

## Parser LLM Fallback (Task 25 A3 — Planejado)

Arquivo futuro: `data/parsers/llm_fallback_parser.dart`
- `canHandle()` retorna `true` (último na cadeia).
- Envia os primeiros 2000 chars do texto ao LLM e parseia o JSON retornado.
- Objetivo: suportar qualquer extrato bancário sem parser dedicado.

## Fluxo

1. Usuário seleciona PDF via `FilePicker`.
2. `ImportPdfUseCase` tenta cada parser na ordem; usa o primeiro que `canHandle()`.
3. Transações parseadas aparecem em `PdfReviewScreen` para revisão.
4. Usuário aceita/edita/descarta cada item.
5. Confirmadas → `CreateTransaction` use case.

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
| Entrada | `MlKitTextRecognizer` (`data/ocr/mlkit_text_recognizer.dart`), único arquivo que importa o ML Kit; demais plataformas → `UnsupportedTextRecognizer` (motor Linux é fase 3) |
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
- **Não verificado sem build:** o manifesto mesclado final e se a telemetria
  chega a enviar algo em runtime. Confirmar com `flutter build apk` +
  `aapt2 dump xmltree`/manifest merger antes do release. Se a permissão nova
  for inaceitável, a decisão (remoção via `tools:node="remove"` ou outro
  motor) precisa de aprovação do dono do projeto — nada foi alterado no
  `AndroidManifest.xml` nesta fase.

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

## Dependências

- [Transações](transactions.md) — transações confirmadas são criadas
- [Categorias](categories.md) — auto-categorização das transações importadas
- [LLM](llm.md) — fallback LLM planejado

# Citations

[1] [Task 25 — A3: Parser PDF com Fallback LLM](../../tasks/25-ai-expansion.md)
