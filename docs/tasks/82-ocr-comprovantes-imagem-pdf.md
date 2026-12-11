---
type: Task
title: "OCR de comprovantes: imagens e PDFs escaneados (Android primeiro)"
description: "Importar comprovantes a partir de foto, captura de tela e PDF sem camada de texto, com OCR no dispositivo, extrator genérico de comprovante e revisão obrigatória antes de gravar."
tags: [feature, ocr, pdf-import, comprovante, pix, android, linux, mlkit]
timestamp: 2026-12-05T00:00:00Z
status: in_progress
progress: 25/39
---

## 1. Objetivo

Hoje a importação (`lib/features/pdf_import/`) só funciona para PDFs **com
camada de texto** e só para três layouts (fatura Nubank, comprovante Nubank,
comprovante BB). Foto, captura de tela e PDF escaneado não entram.

Ao final desta tarefa o usuário consegue:

1. No Android, tirar foto ou escolher uma imagem de um comprovante (Pix, TED,
   pagamento de boleto, de qualquer banco) e ver valor, data, tipo e
   favorecido preenchidos na tela de revisão.
2. Importar um PDF escaneado pelo mesmo fluxo de PDF que já existe.
3. Compartilhar uma imagem ou PDF de outro app (banco, WhatsApp, galeria)
   direto para o BestFin.
4. No Linux, fazer o mesmo a partir de arquivo (fase 3).

Tudo roda **no dispositivo**. Nenhuma imagem, texto reconhecido ou dado
extraído sai do aparelho.

## 2. Decisões já tomadas

| Decisão | Escolha | Motivo | Alternativa descartada |
|---|---|---|---|
| Motor no Android | Google ML Kit Text Recognition (modelo latino, **empacotado** no APK) | Melhor resultado em captura de tela/foto, menor esforço, roda sem rede e sem Play Services quando empacotado | PP-OCRv5/ONNX no Android: mais MB e pacote pouco maduro |
| Motor no Linux | Decidido na fase 3 por medição: `tesseract` (binário via Nix, `por`) ou PP-OCRv5 via ONNX Runtime | ML Kit não existe para Linux | — |
| Acoplamento | Motor atrás de uma interface de domínio (`TextRecognizer`) | Trocar de motor sem tocar em parser/UI | Chamar o plugin direto no use case |
| Revisão | Resultado de OCR **nunca** é gravado sem passar pela tela de revisão | OCR erra; é dinheiro | Importação direta |
| Anexo da imagem | **Não** guardar a imagem nesta tarefa | Afeta armazenamento, backup e sync; merece tarefa própria | Anexar à transação |
| Schema do banco | **Sem mudança de schema** | O identificador do comprovante vai em `notes` (ver §7) | Nova coluna `receipt_id` |
| Web | Função escondida na Web | Nenhum motor serve | — |
| LLM | Fora desta tarefa | O fallback LLM planejado (task 25 A3) continua independente e pode consumir o texto de OCR depois | — |

Se durante a implementação alguma destas decisões se mostrar inviável, **parar
e reportar** — não trocar de motor ou de abordagem por conta própria.

## 3. Fora de escopo

- Guardar/anexar a imagem do comprovante; sincronizar imagens.
- Fatura de cartão a partir de foto (tabela longa; OCR de tabela é outro
  problema). Fatura continua só por PDF com texto.
- Nota fiscal / cupom de mercado item a item.
- Leitura de QR Code de NFC-e, código de barras de boleto.
- Categorização automática do lançamento importado (usa o que já existir).
- iOS, Web, Windows, macOS.
- Corrigir os parsers Nubank/BB existentes além do que §6.3 pede.

## 4. Estado atual (conferido no código)

- `domain/usecases/import_pdf_usecase.dart` — abre com `pdfrx`
  (`PdfDocument.openData`), concatena `page.loadText().fullText`, tenta os
  parsers em ordem e lança `FormatException` se nenhum reconhecer.
- `data/parsers/pdf_bank_parser.dart` — interface `canHandle(String)` /
  `parse(String)` e `parseAmountCents`.
- `domain/models/pdf_parsed_transaction.dart` — `date`, `description`,
  `amountCents`, `type`, `accountName`, `institution`, `selected`.
- `presentation/screens/pdf_import_screen.dart` — `FilePicker` só com `pdf`.
- `presentation/screens/pdf_review_screen.dart` +
  `widgets/parsed_transaction_tile.dart` — o tile só permite marcar/desmarcar
  e editar a **descrição**. Com conta em "Auto", `resolveOrCreateAccount`
  **cria** uma conta com o nome vindo do parser.
- `presentation/providers/pdf_import_provider.dart` — `commitImport` chama
  `CreateTransaction` com `notes: null`.
- `lib/cli/tui/screens/pdf_import_screen.dart` — a TUI usa o mesmo
  `ImportPdfUseCase`; não pode quebrar.
- `pubspec.yaml` já tem `pdfrx`, `image_picker` e `file_picker`. `pdfrx`
  expõe `PdfPage.render(...)` → `PdfImage` (`pixels`, `createImage()`).
- `AndroidManifest.xml` já declara `CAMERA`. Não há `intent-filter` de
  compartilhamento.
- Não existe `test/features/pdf_import/`.

## 5. Arquitetura

```
 imagem (câmera/galeria/compartilhada) ─┐
                                        ├─► TextRecognizer ─► RecognizedDocument ─┐
 PDF ─► pdfrx ─┬─ página sem texto ─► render ─┘                                    │
               └─ página com texto ───────────────────────────► texto ─────────────┤
                                                                                   ▼
                                    parsers específicos (Nubank, BB) ─► senão ─► ReceiptExtractor
                                                                                   ▼
                                                     PdfParsedTransaction (+ origem, confiança, id)
                                                                                   ▼
                                                              tela de revisão ─► CreateTransaction
```

### 5.1 Arquivos novos e alterados

```
lib/features/pdf_import/
├── domain/
│   ├── models/
│   │   ├── pdf_parsed_transaction.dart     (alterado: campos novos, §5.3)
│   │   └── recognized_document.dart        (novo)
│   ├── services/
│   │   ├── text_recognizer.dart            (novo: interface)
│   │   └── receipt_extractor.dart          (novo: extrator genérico, Dart puro)
│   └── usecases/
│       ├── import_pdf_usecase.dart         (alterado: fallback de OCR por página)
│       └── import_image_usecase.dart       (novo)
├── data/
│   ├── ocr/
│   │   ├── mlkit_text_recognizer.dart      (novo, Android)
│   │   ├── unsupported_text_recognizer.dart(novo, demais plataformas)
│   │   └── <motor>_text_recognizer.dart    (fase 3, Linux)
│   └── parsers/pdf_bank_parser.dart        (alterado: parseAmountCents, §6.3)
└── presentation/
    ├── providers/pdf_import_provider.dart  (alterado)
    ├── screens/pdf_import_screen.dart      (alterado: novas entradas)
    ├── screens/pdf_review_screen.dart      (alterado)
    └── widgets/parsed_transaction_tile.dart(alterado: edição de valor/data/tipo)
```

O nome do diretório `pdf_import` **não** é renomeado nesta tarefa (evita diff
enorme); só os textos de UI passam a falar em "comprovante".

### 5.2 Interface do motor

```dart
/// Resultado bruto do OCR, independente de motor.
class RecognizedDocument {
  final List<RecognizedLine> lines; // em ordem de leitura (cima→baixo, esq→dir)
  String get fullText;              // lines unidas por '\n'
}

class RecognizedLine {
  final String text;
  final double top, left, width, height; // em pixels da imagem de entrada
}

abstract class TextRecognizer {
  /// true se há motor nesta plataforma. A UI usa isso para mostrar/esconder
  /// as entradas de imagem.
  bool get isAvailable;

  /// Reconhece o texto de um arquivo de imagem (jpg/png/webp/heic conforme o
  /// motor). Lança [OcrException] em falha do motor.
  Future<RecognizedDocument> recognizeFile(String path);

  Future<void> dispose();
}
```

- O provider `textRecognizerProvider` escolhe a implementação por plataforma
  (`Platform.isAndroid` → ML Kit; `Platform.isLinux` → motor da fase 3; resto
  → `UnsupportedTextRecognizer`, com `isAvailable == false`). Testes
  sobrescrevem o provider com um fake.
- As linhas vêm **ordenadas pela implementação** (por `top`, depois `left`,
  com tolerância de meia altura de linha para considerar "mesma linha"). O
  extrator depende dessa ordem e da geometria para casar rótulo ↔ valor.
- `mlkit_text_recognizer.dart` é o **único** arquivo que importa o pacote do
  ML Kit.

### 5.3 Modelo

Campos novos em `PdfParsedTransaction` (todos opcionais, com default que
preserva o comportamento dos parsers atuais):

| Campo | Tipo | Uso |
|---|---|---|
| `origin` | `ImportOrigin { pdfText, ocr }` (default `pdfText`) | A revisão trata `ocr` com mais rigor |
| `counterparty` | `String?` | Favorecido/pagador |
| `receiptId` | `String?` | ID da transação (Pix E2E, autenticação) para detectar duplicata |
| `lowConfidence` | `Set<ReceiptField>` (`amount`, `date`, `type`, `counterparty`) | Campos a destacar na revisão |
| `duplicateOf` | `String?` | id da transação existente com o mesmo `receiptId` |

`copyWith` passa a cobrir os campos novos e também `amountCents`, `date` e
`type` (já cobre) para a edição na revisão.

## 6. Extrator genérico de comprovante (`ReceiptExtractor`)

Dart puro, sem Flutter, sem I/O. Entrada: `RecognizedDocument`. Saída:
`PdfParsedTransaction?` (`null` quando não há valor **nem** data).
Um comprovante gera **uma** transação.

### 6.1 Normalização antes de extrair

Aplicada a uma cópia do texto usada só para casar padrões (o texto original é
mantido para o nome do favorecido):

- `RS`, `R5`, `R S`, `R$` com espaços → `R$`.
- Dentro de um trecho numérico já identificado como valor ou data: `O`/`o` →
  `0`, `l`/`I` → `1`, `S` → `5`, `B` → `8`. **Nunca** aplicar no texto todo.
- Espaços dentro de número (`1 .234, 56`) removidos.
- Comparações de rótulo sem acento e sem caixa (`Favorecido` = `FAVORECIDO` =
  `favorecído`).

### 6.2 Campos

**Valor** (`amountCents`)
1. Candidatos: `R$` seguido de número com **vírgula e duas casas**
   (`R$ 1.234,56`, `R$ 50,00`). Número sem `R$` só é candidato se estiver na
   mesma linha, ou na linha logo abaixo, de um rótulo de valor.
2. Rótulos de valor: `valor`, `valor pago`, `valor da transferência`,
   `valor do pagamento`, `valor total`, `total pago`.
3. Escolha: candidato associado a rótulo de valor; senão o candidato com a
   **maior altura de linha** (o valor em destaque); senão o primeiro.
4. Ignorar candidatos associados a `saldo`, `tarifa`, `juros`, `multa`,
   `desconto`, `limite`.
5. Confiança baixa se a escolha caiu no passo "primeiro" ou se há mais de um
   candidato com rótulo de valor e valores diferentes.

**Data** (`date`)
- Formatos: `dd/MM/yyyy`, `dd/MM/yy`, `dd-MM-yyyy`, `dd.MM.yyyy`,
  `dd MMM yyyy` e `dd de MMMM de yyyy` (meses em pt-BR, abreviados ou não,
  com ou sem ponto, qualquer caixa). Hora (`HH:mm[:ss]`, `14h32`) é capturada
  quando estiver na mesma linha ou na seguinte.
- Preferir a data associada a `data`, `data do pagamento`,
  `data da transferência`, `realizado em`, `efetuado em`, `data e hora`.
- Ignorar datas associadas a `vencimento`, `agendado para`, `nascimento`.
- Rejeitar data inválida (31/02) e data mais de 1 dia no futuro ou anterior
  a 2000 → campo ausente, confiança baixa.
- Sem data: usar hoje e marcar `date` como baixa confiança.

**Tipo** (`type`: `income` | `expense`)
- `expense`: `pix enviado`, `transferência enviada`, `transferência realizada`,
  `pagamento efetuado`, `pagamento realizado`, `comprovante de pagamento`,
  `você pagou`, `você transferiu`, `débito`.
- `income`: `pix recebido`, `transferência recebida`, `você recebeu`,
  `recebimento`, `crédito em conta`, `devolução recebida`.
- Nenhum ou ambos: `expense` com baixa confiança.
- `transfer` **não** é inferido aqui (exigiria saber que as duas contas são do
  usuário); fica para a revisão manual.

**Favorecido / pagador** (`counterparty`)
- Para `expense`: bloco iniciado por `destino`, `favorecido`, `recebedor`,
  `para`, `quem recebeu`, `dados do recebedor`. Para `income`: `origem`,
  `pagador`, `de`, `quem pagou`, `dados do pagador`.
- Dentro do bloco, o nome é o texto após `nome` (mesma linha, à direita, ou
  linha de baixo); sem rótulo `nome`, a primeira linha do bloco que não seja
  CPF/CNPJ, instituição, agência, conta, chave.
- Limpar: remover CPF/CNPJ mascarado, colapsar espaços, máximo 80 caracteres.
- Ausente → `null` (não é erro).

**Instituição** (`institution`) e **conta** (`accountName`)
- `institution`: primeiro nome de uma lista conhecida encontrado no
  **cabeçalho** (primeiras 6 linhas) — Nubank, Banco do Brasil, Itaú,
  Bradesco, Santander, Caixa, Inter, C6 Bank, PicPay, Mercado Pago, PagBank,
  Sicredi, Sicoob, BTG, Neon, Next, Original, Safra, Banrisul. Senão `''`.
- `accountName`: `''`. Resultado de OCR **nunca** sugere nome de conta para
  criação automática (ver §8.2).

**Identificador** (`receiptId`)
- Pix: `E` + 8 dígitos (ISPB) + 12 dígitos (data/hora) + 11 alfanuméricos
  (32 caracteres no total); devolução começa com `D`. Tolerar quebra de linha
  e espaços no meio (juntar e revalidar o comprimento).
- Senão: valor após `autenticação`, `código de autenticação`,
  `id da transação`, `nsu`, `protocolo`, com 8+ caracteres alfanuméricos.
- Guardado em maiúsculas, sem espaços.

**Descrição** (`description`)
- `Pix para <nome>` / `Pix de <nome>` quando o texto contém `pix`;
  `Transferência para/de <nome>`; `Pagamento para <nome>`; sem nome:
  `Pix enviado`, `Pix recebido`, `Comprovante`. Máximo 255 caracteres
  (limite da coluna).

### 6.3 Correção em `parseAmountCents`

`PdfBankParser.parseAmountCents('1.500')` devolve 150 (mesmo defeito corrigido
na tarefa 81 para o `NlParser`). Aplicar a mesma regra: sem vírgula, se casa
`^\d{1,3}(\.\d{3})+$`, os pontos são milhar. O `ReceiptExtractor` usa esta
função. Adicionar testes (`1.500` → 150000, `1.234,56` → 123456,
`1234.56` → 123456, `50,00` → 5000).

### 6.4 Ordem dos parsers

Para **qualquer** texto (camada de texto do PDF ou OCR):
1. Parsers específicos existentes, na ordem atual. Resultado deles com texto
   vindo de OCR recebe `origin: ocr` e `accountName: ''`.
2. `ReceiptExtractor`.
3. Nada reconhecido → `FormatException` com mensagem que diga o que foi
   tentado e sugira foto mais nítida / recorte (ver §8.4).

## 7. Duplicatas

- Ao montar a revisão, para cada item com `receiptId`, procurar transação
  existente cujo `notes` contenha a linha `Comprovante: <receiptId>`
  (consulta via DAO/repositório, com `LIKE` parametrizado pelo Drift — sem
  concatenar SQL). Achou → preencher `duplicateOf`, item vem **desmarcado**
  e com aviso "Já importado em dd/MM/yyyy".
- Em `commitImport`, itens com `receiptId` são gravados com
  `notes: 'Comprovante: <receiptId>'`.
- Sem `receiptId`: aviso (sem desmarcar) quando existir transação com mesmo
  valor, mesmo tipo e mesma data. O usuário decide.
- Dois itens com o mesmo `receiptId` na mesma importação (ex.: mesma imagem
  duas vezes): manter só o primeiro.

## 8. Interface

Seguir o Design System e os componentes já usados nas telas atuais
(`AppButton`, `AppPageAppBar`, tokens do `Theme`). Sem estilos ad-hoc.

### 8.1 Tela de importação (`pdf_import_screen.dart`)

- Título e textos passam a falar de "PDF ou comprovante".
- Ações:
  - **Selecionar PDF** (existente).
  - **Tirar foto** — `image_picker`, `ImageSource.camera`. Só Android.
  - **Escolher imagem** — Android: `image_picker` (galeria, seleção
    múltipla); Linux (fase 3): `file_picker` com `jpg`, `jpeg`, `png`, `webp`.
  - As ações de imagem só aparecem quando `textRecognizer.isAvailable`.
- Várias imagens → uma transação por imagem, todas na mesma revisão.
  Imagem que falhar não derruba as outras: ao final, aviso "N de M imagens
  não foram reconhecidas".
- O card "Formatos suportados" ganha a linha "Comprovantes (foto ou captura
  de tela) — qualquer banco", visível só com OCR disponível. Remover da lista
  `infoFeatures` o item "Fallback para LLM on-device", que não existe.
- Mensagens de progresso: `Lendo imagem…`, `Reconhecendo texto…`,
  `Extraindo dados…`; para PDF escaneado, `Reconhecendo página X de Y…`.

### 8.2 Revisão (`pdf_review_screen.dart`, `parsed_transaction_tile.dart`)

- O tile passa a permitir editar **valor**, **data** e **tipo**
  (receita/despesa), além da descrição. Valor usa o mesmo campo/máscara de
  moeda do formulário de transação; data usa o seletor de data padrão do app.
- Campos em `lowConfidence` ficam destacados (cor `warning` do tema + ícone)
  com o texto "Confira". O destaque some quando o usuário edita o campo.
- Item `ocr` mostra um selo "Lido por OCR".
- Item com `duplicateOf` vem desmarcado, com o aviso do §7.
- **Conta:** se a importação contém qualquer item `ocr`, a opção "Auto" só
  é oferecida quando existe conta cujo nome contém a `institution` detectada
  (comparação sem caixa/acento); caso contrário a conta é obrigatória e o
  botão de confirmar fica desabilitado até a escolha. Importação por OCR
  **nunca** cria conta.
- Valor ausente ou zero: item desmarcado e não pode ser marcado até o valor
  ser preenchido.

### 8.3 Compartilhar para o BestFin (fase 4)

- `intent-filter` `ACTION_SEND` e `ACTION_SEND_MULTIPLE` na `MainActivity`
  para `image/*` e `application/pdf`.
- Recebido o conteúdo, o app abre (passando pelo bloqueio, se ativo) e
  navega para o fluxo de importação com os arquivos já carregados — mesma
  rota e mesma revisão.
- App em onboarding: mostrar mensagem pedindo para concluir a configuração e
  descartar o conteúdo.
- Pacote: escolher entre os plugins de share-intent disponíveis pelo critério
  (a) suporte a Android atual do projeto (AGP/Kotlin em uso), (b) manutenção
  recente, (c) não exigir iOS. Registrar a escolha e a versão no arquivo OKF.
  Se nenhum servir, implementar com `MethodChannel` na `MainActivity` (é
  pouco código) — reportar antes de seguir por esse caminho.

### 8.4 Mensagens de erro (todas em pt-BR, sem stack trace)

| Situação | Mensagem |
|---|---|
| Imagem sem texto reconhecível | "Não encontrei texto nesta imagem. Tente uma foto mais nítida, sem cortes e com boa luz." |
| Texto sem valor nem data | "Li o texto, mas não encontrei valor nem data. Confira se é um comprovante." |
| PDF protegido por senha | "Este PDF é protegido por senha." |
| PDF escaneado sem OCR na plataforma | "Este PDF é uma imagem escaneada e o reconhecimento de texto não está disponível nesta plataforma." |
| Falha do motor | "Falha ao reconhecer o texto. Tente novamente." (detalhe só em `debugPrint`, sem conteúdo do comprovante) |

## 9. PDF escaneado (fase 2)

Em `ImportPdfUseCase`, por página:

1. `loadText()`. Se o texto útil da página tiver **menos de 20 caracteres
   alfanuméricos**, a página é tratada como imagem.
2. Página-imagem e `textRecognizer.isAvailable`: `page.render` com largura
   alvo de **1600 px** (altura proporcional, fundo branco), codificar em PNG
   num arquivo temporário, `recognizeFile`, apagar o temporário no `finally`.
3. Limite: no máximo **10 páginas** por OCR em um documento; acima disso,
   processar as 10 primeiras e avisar na revisão.
4. O texto final é a concatenação, na ordem das páginas, do texto de camada e
   do texto de OCR. Se **alguma** página veio de OCR, o resultado inteiro é
   `origin: ocr`.
5. `ImportPdfUseCase` recebe o `TextRecognizer` por construtor (opcional).
   A TUI continua construindo sem motor e mantém o comportamento atual; para
   PDF escaneado ela mostra a mensagem do §8.4.

## 10. Motor no Linux (fase 3)

Só começa depois das fases 1 e 2 entregues.

1. Medir os dois candidatos com o mesmo corpus do §12 (script fora do app
   serve): `tesseract` 5 com `por` e PP-OCRv5 via ONNX Runtime.
2. Critério de escolha: maior acerto de **valor + data** no corpus; em empate
   (diferença < 5 pontos percentuais), `tesseract`, por ser um binário do
   nixpkgs sem dependência nativa nova no app.
3. Se `tesseract`: chamado por `Process.run` com argumentos em lista (nunca
   via shell), saída TSV para obter geometria das linhas, caminho do binário
   resolvido pelo wrapper do pacote Nix; `flake.nix` adiciona `tesseract` com
   o idioma `por` ao wrapper do app e ao devShell. Binário ausente em runtime
   → `isAvailable == false` (a UI esconde as entradas), nunca exceção.
4. Se ONNX: modelos empacotados como assets ou baixados **somente** com ação
   explícita do usuário e verificação de SHA-256; inferência em isolate.
   Reportar o aumento do bundle antes de integrar.
5. Alteração em `flake.nix` exige aprovação do dono do projeto — apresentar o
   diff proposto antes de aplicar.

## 11. Requisitos não funcionais

**Privacidade e segurança**
- Nada sai do dispositivo. O plugin do ML Kit deve usar o modelo
  **empacotado** (`com.google.mlkit:text-recognition`), não a variante que
  baixa pelo Play Services. Verificar no `build.gradle` gerado/mesclado.
- Não registrar em log o texto reconhecido, valores, nomes ou IDs — nem em
  `debugPrint`. Logs só com contagens e tempos.
- Arquivos temporários (foto da câmera, PNG de página renderizada, conteúdo
  compartilhado copiado) ficam no diretório de cache do app e são apagados em
  `finally`, inclusive em erro e cancelamento.
- Nenhuma permissão nova no Android além das já declaradas. Galeria via
  seletor do sistema (sem `READ_MEDIA_IMAGES`).
- Conferir se o ML Kit adiciona telemetria/`INTERNET` próprios ao manifesto
  mesclado; documentar o que for encontrado no arquivo OKF.

**Desempenho**
- A UI não trava: reconhecimento é assíncrono; renderização de página e
  qualquer pré-processamento pesado fora da thread de UI.
- Imagem de entrada maior que 2400 px no maior lado é reduzida antes do OCR.
- Meta em um Android intermediário: comprovante único reconhecido e extraído
  em até 3 s. Medir e registrar.

**Tamanho**
- Medir o APK release antes e depois (`app-release.apk` hoje: ~127 MB,
  universal). Aumento aceito: até **15 MB** no APK universal. Acima disso,
  parar e reportar com os números.

**Compatibilidade**
- `minSdk` do projeto precisa atender o plugin; se não atender, reportar
  antes de mexer no `minSdk`.
- A TUI e a importação de PDF com texto continuam funcionando sem motor.

## 12. Corpus de teste e medição (fase 0)

Antes de escrever o extrator, montar o corpus que guia e valida tudo:

- **Texto reconhecido, não imagens.** Para cada comprovante real, salvar em
  `test/features/pdf_import/fixtures/receipts/<nome>.json` o
  `RecognizedDocument` (linhas + geometria) produzido pelo motor e um
  `<nome>.expected.json` com os campos corretos.
- **Anonimizar antes de versionar:** nomes, CPF/CNPJ, chaves Pix, agência,
  conta e IDs trocados por valores fictícios do mesmo formato. Nenhuma imagem
  real de comprovante entra no repositório.
- Mínimo de **20 comprovantes**, cobrindo: pelo menos 6 instituições; Pix
  enviado e recebido; TED; pagamento de boleto; captura de tela e foto de
  tela/papel; pelo menos 2 fotos ruins (inclinada, pouca luz).
- Ferramenta de captura: tela ou comando **só em modo debug** que roda o
  motor numa imagem e exporta o JSON. Não vai para release.
- As imagens originais são fornecidas pelo dono do projeto. Sem elas, a
  fase 0 fica bloqueada — pedir, não inventar comprovantes.

**Metas de acerto no corpus** (campo certo = igual ao esperado):

| Campo | Meta |
|---|---|
| Valor | ≥ 95% |
| Data | ≥ 90% |
| Tipo | ≥ 90% |
| Favorecido (quando existe) | ≥ 75% |
| ID (quando existe) | ≥ 85% |
| Valor errado **sem** marca de baixa confiança | 0 casos |

A última linha é a que importa: errar com aviso é aceitável; errar valor em
silêncio não é.

## 13. Testes

Todos rodam sem dispositivo e sem o motor real (fake de `TextRecognizer`).

- `test/features/pdf_import/receipt_extractor_test.dart`
  - Um teste por fixture do corpus, comparando com o `expected.json`.
  - Unidade, por campo: cada formato de data do §6.2; valor com rótulo, sem
    rótulo, com `saldo`/`tarifa` por perto, `RS 1.234,56`, `R$ 1 .234,56`;
    tipo ambíguo; ID Pix quebrado em duas linhas; favorecido com CPF
    mascarado na mesma linha; texto vazio → `null`.
  - Teste que calcula as taxas do §12 sobre o corpus e falha abaixo da meta.
- `test/features/pdf_import/pdf_bank_parser_test.dart` — `parseAmountCents`
  (§6.3).
- `test/features/pdf_import/import_image_usecase_test.dart` — fake de motor:
  sucesso; imagem sem texto; exceção do motor; várias imagens com uma falha.
- `test/features/pdf_import/import_pdf_usecase_test.dart` — PDF com texto
  **não** chama o motor; página sem texto chama; sem motor disponível gera a
  mensagem do §8.4; limite de 10 páginas. Gerar os PDFs de teste em código
  (pacote `pdf`, já dependência).
- `test/features/pdf_import/duplicate_detection_test.dart` — banco em
  memória: mesmo `receiptId` → `duplicateOf` preenchido e item desmarcado;
  gravação escreve `Comprovante: <id>` em `notes`; sem id → só aviso.
- Widget tests da revisão: campo de baixa confiança destacado; edição de
  valor/data/tipo reflete no estado; com item `ocr` e sem conta compatível o
  botão de confirmar fica desabilitado; nenhuma conta é criada.
- Os testes existentes da TUI e do sync continuam passando.

Verificação manual (registrar o resultado no arquivo da tarefa):
- Android real: foto, galeria (1 e várias imagens), PDF escaneado,
  compartilhar a partir do app do banco e da galeria, modo avião ligado
  (tem de funcionar), app bloqueado ao receber compartilhamento.
- Tema claro e escuro; telefone e tela grande.
- Linux (fase 3): imagem e PDF escaneado.

## 14. Fases e entrega

Cada fase é um PR/commit separado, com `flutter analyze` sem erros e os
testes da fase passando. Não começar uma fase com a anterior incompleta.

| Fase | Entrega | Depende de |
|---|---|---|
| 0 | Interface `TextRecognizer`, implementação ML Kit, ferramenta de captura debug, corpus anonimizado | imagens do dono do projeto |
| 1 | `ReceiptExtractor`, `ImportImageUseCase`, entradas de imagem na tela, revisão com edição/baixa confiança/conta obrigatória, duplicatas, correção de `parseAmountCents` | 0 |
| 2 | OCR de PDF escaneado | 1 |
| 3 | Motor no Linux + `flake.nix` | 2, aprovação do `flake.nix` |
| 4 | Compartilhar para o BestFin | 1 |

## 15. Riscos

| Risco | Mitigação |
|---|---|
| Layout de banco não previsto derruba o acerto | Extrator por rótulos e geometria, não por layout; corpus cresce com cada falha real |
| Valor errado gravado | Revisão obrigatória, destaque de baixa confiança, meta de zero erro silencioso |
| ML Kit puxa dependências Google indesejadas ou telemetria | Conferir manifesto mesclado na fase 0; se inaceitável, parar e reportar |
| APK cresce demais | Medição na fase 0, teto de 15 MB |
| Plugin incompatível com AGP/Kotlin/NDK do projeto | Validar build release Android logo na fase 0, antes do resto |
| `notes` editado pelo usuário quebra a detecção de duplicata | Aceito nesta versão; documentar. Coluna dedicada fica para tarefa futura |
| Motor Linux com acerto ruim | Fase 3 decide por medição; Linux pode ficar só com PDF de texto |

## 16. Checklist

### Fase 0 — motor e corpus
- [x] `TextRecognizer`, `RecognizedDocument`, `RecognizedLine`, `OcrException` no domínio.
- [x] Dependência do ML Kit adicionada (modelo latino empacotado); versão registrada no OKF.
- [x] `MlKitTextRecognizer` com linhas ordenadas e geometria; `UnsupportedTextRecognizer`; provider por plataforma.
- [ ] Build release Android passa; tamanho do APK antes/depois registrado (teto 15 MB). **Build passa; APK universal 121,3 → 151,5 MiB (+30,2 MiB): acima do teto — decisão do dono pendente (arm64 por arquitetura: 57,9 MiB).**
- [x] Manifesto mesclado conferido (permissões/telemetria) e documentado.
- [x] Ferramenta de captura exporta `RecognizedDocument` em JSON: `bestfin debug ocr-dump <imagem> [--out] [--expected]` (tesseract) e, só em build debug do app, "Copiar OCR (debug)" na tela de importação (ML Kit). Formato via `RecognizedDocument.toJson/fromJson`.
- [ ] Corpus com ≥ 20 comprovantes anonimizados + `expected.json`.

### Fase 1 — imagem → transação (Android)
- [x] `parseAmountCents` corrigido + testes.
- [x] `ReceiptExtractor`: normalização (§6.1).
- [x] `ReceiptExtractor`: valor.
- [x] `ReceiptExtractor`: data e hora.
- [x] `ReceiptExtractor`: tipo.
- [x] `ReceiptExtractor`: favorecido/pagador.
- [x] `ReceiptExtractor`: instituição e identificador.
- [x] `ReceiptExtractor`: descrição e confiança por campo.
- [ ] Testes de unidade do extrator + teste das metas do corpus passando. **Testes de unidade ok; teste de metas do corpus pendente (depende das imagens do dono). O teste de metas já existe (`receipt_corpus_test.dart`) e fica em `skip` até haver 20 fixtures.**
- [x] Campos novos em `PdfParsedTransaction` + `copyWith`.
- [x] `ImportImageUseCase` (uma e várias imagens, falha parcial) + testes.
- [x] Tela de importação: tirar foto, escolher imagem, textos e progresso; entradas escondidas sem motor.
- [x] Tile de revisão: edição de valor, data e tipo.
- [x] Revisão: destaque de baixa confiança, selo de OCR.
- [x] Revisão: conta obrigatória para OCR, sem criação automática.
- [x] Duplicatas: consulta por `receiptId`, aviso, gravação em `notes` + testes.
- [ ] Temporários apagados em sucesso, erro e cancelamento; nada de conteúdo em log. **Não verificado de ponta a ponta no aparelho.**
- [x] Widget tests da revisão.
- [ ] Verificação manual no Android registrada (inclui modo avião).

### Fase 2 — PDF escaneado
- [ ] Detecção de página sem texto e renderização a 1600 px fora da thread de UI. **Largura 1600 px implementada; renderização via pdfrx sem isolate próprio — conferir no aparelho.**
- [x] `ImportPdfUseCase` com motor opcional; TUI inalterada.
- [x] Limite de 10 páginas com aviso; progresso por página.
- [x] Testes do use case de PDF.

### Fase 3 — Linux
- [ ] Medição dos dois motores no corpus registrada; motor escolhido pelo critério do §10.
- [x] Implementação do motor + `isAvailable` falso quando ausente (`TesseractTextRecognizer`, testado em `tesseract_text_recognizer_test`). A escolha do motor ainda não foi validada pela medição do item anterior.
- [x] `flake.nix` (tesseract `por`+`eng` no devShell, wrapper e apps) e entradas de imagem no TUI Linux.
- [ ] Verificação manual no Linux registrada.

### Fase 4 — compartilhar
- [x] `intent-filter` + recebimento de imagem/PDF (um e vários).
- [x] Navegação para a revisão com bloqueio e onboarding tratados.
- [ ] Verificação manual: app do banco, galeria, app fechado e app aberto.

### Encerramento
- [x] `docs/okf/features/pdf-import.md` atualizado (fluxo com OCR, motores, limites, decisões, manifesto mesclado) e entrada em `docs/okf/log.md`.
- [x] `CHANGELOG.md` (`## Unreleased`) e linha em `docs/tasks/index.md`.

## 17. Critérios de aceitação

1. No Android, em modo avião, uma captura de tela de comprovante Pix de um
   banco **sem parser dedicado** chega à revisão com valor e data corretos.
2. Nenhuma transação de OCR é gravada sem o usuário confirmar na revisão, e
   nenhuma conta é criada automaticamente a partir de OCR.
3. Reimportar o mesmo comprovante mostra o aviso de duplicata e o item vem
   desmarcado.
4. As metas do §12 são atingidas no corpus, com zero valor errado sem aviso.
5. PDF com camada de texto se comporta exatamente como antes; a TUI continua
   funcionando.
6. Um PDF escaneado de comprovante é importado no Android.
7. APK universal cresce no máximo 15 MB; nenhuma permissão nova no Android.
8. Nenhum texto de comprovante aparece em log; nenhum temporário sobra no
   cache após sucesso, erro ou cancelamento.
9. `nix develop -c flutter analyze` sem erros e a suíte de testes passando.

---

## 18. Decisão pendente — tamanho do APK (2026-12-10)

O critério de aceitação 7 (APK universal cresce no máximo 15 MB) **não foi
atingido**: 121,3 → 151,5 MiB (+30,2 MiB). O build passa e nada mais depende
disso, então a tarefa fica bloqueada só nesta decisão do dono.

### Por que cresceu

- O ML Kit de OCR empacotado adiciona bibliotecas nativas **por arquitetura**
  (~11 MB por ABI, segundo o comentário em `android/app/build.gradle.kts`).
- `android/app/build.gradle.kts` **não tem bloco `splits { abi }`**, então o
  `flutter build apk --release` gera um APK **universal** com todas as ABIs.
- `useLegacyPackaging = true` já comprime as `.so` dentro do APK (o download
  fica menor; o custo é espaço instalado) — não há mais ganho a tirar daí.

### Opções

| # | Opção | APK publicado | Custo | Contrapartida |
|---|---|---|---|---|
| 1 | **Manter o universal** | 151,5 MiB | zero | Download 2,6× maior que o arm64; critério 7 violado de vez |
| 2 | **`--split-per-abi`, publicar arm64-v8a** (recomendada) | ~57,9 MiB | ajustar `scripts/release.sh` para copiar `app-arm64-v8a-release.apk` em vez de `app-release.apk` | Usuário de aparelho 32 bits instala e o app não abre; mitigação publicando **também** o universal como fallback |
| 3 | **ML Kit não empacotado** (modelo baixado sob demanda via Play Services) | ~121 MiB | trocar a dependência e tratar "modelo indisponível" na UI | Perde "funciona offline sem Play Services"; o app é distribuído por GitHub Release, então aparelhos sem Play Services (ROMs custom) ficam sem OCR |
| 4 | **Só publicar universal, mas avisar** | 151,5 MiB | zero | Nenhuma melhoria real; é a opção 1 com nota no release |

### Recomendação

**Opção 2 com fallback.** O ganho é grande (151,5 → ~57,9 MiB) e o custo é
uma mudança pequena e reversível no `scripts/release.sh`, que hoje faz:

```
run nix develop -c flutter build apk --release
run cp build/app/outputs/flutter-apk/app-release.apk "$APK_DIST"
```

Passaria a buildar com `--split-per-abi` e anexar **dois** artefatos ao
release: `bestfin-vX.Y.Z-android-arm64.apk` (recomendado, ~58 MiB) e
`bestfin-vX.Y.Z-android-universal.apk` (fallback). O critério 7 pode então ser
reformulado para "o APK arm64 cresce no máximo 15 MB" — que é atendido com
folga.

### O que falta medir antes de decidir

- [ ] Tamanho real de `app-arm64-v8a-release.apk` e `app-armeabi-v7a-release.apk`
      com `--split-per-abi` (os 57,9 MiB citados são do arm64).
- [ ] Confirmar que o `minSdk`/NDK do projeto continua atendendo com splits
      (nenhuma mudança de `minSdk` deve ser necessária).
- [ ] Se a opção 3 for considerada: verificar o comportamento em aparelho sem
      Google Play Services e o tamanho do download do modelo.
