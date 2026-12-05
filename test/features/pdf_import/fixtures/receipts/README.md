# Corpus de comprovantes (tarefa 82, §12)

Texto reconhecido por OCR, **nunca imagens**. Cada comprovante vira dois
arquivos:

- `<nome>.json` — o `RecognizedDocument` (linhas + geometria) produzido pelo
  motor de OCR;
- `<nome>.expected.json` — os campos corretos:

```json
{
  "amountCents": 12345,
  "date": "2026-11-03",
  "type": "expense",
  "counterparty": "Fulano de Tal",
  "receiptId": "E00000000202611031200abcdef123456"
}
```

`counterparty` e `receiptId` ficam `null` quando o comprovante não tem.

## Capturar

```bash
bestfin debug ocr-dump comprovante.png \
  --out test/features/pdf_import/fixtures/receipts --expected
# no checkout, sem instalar: nix run .#bestfin -- debug ocr-dump ...
```

Usa o tesseract (`por`) do devShell. Para o motor do Android (ML Kit), a
tela Importar PDF tem, só em build debug, o botão "Copiar OCR (debug)",
que copia o mesmo JSON para a área de transferência.

O `--expected` grava o que o extrator leu como ponto de partida: **revise e
corrija à mão**, campo a campo.

## Antes de versionar

Anonimize nos dois arquivos: nomes, CPF/CNPJ, chaves Pix, agência, conta e
IDs, trocando por valores fictícios do mesmo formato (mesmo tamanho e
máscara, para não mudar a leitura do extrator).

## Cobertura mínima

20 comprovantes; ao menos 6 instituições; Pix enviado e recebido; TED;
boleto; captura de tela e foto; 2 fotos ruins (inclinada, pouca luz).

Com 20 ou mais, `receipt_corpus_test.dart` passa a cobrar as metas do §12
(valor ≥ 95%, data ≥ 90%, tipo ≥ 90%, favorecido ≥ 75%, ID ≥ 85% e nenhum
valor errado sem aviso de baixa confiança).
