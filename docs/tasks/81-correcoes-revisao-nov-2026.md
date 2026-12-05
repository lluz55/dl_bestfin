---
type: Task
title: "Correções da revisão de código (nov/2026) — lote 1"
description: "Cinco bugs verificados na revisão: valor com separador de milhar sem centavos, ordem de merge do sync, cartão sem conta local, chave privada em mensagem de erro do script de release e iterações do KDF de backup sem limite."
tags: [bug, sync, cli, nl-parser, backup, seguranca, release]
timestamp: 2026-11-10T12:00:00Z
status: completed
progress: 11/11
---

## Descrição

Lote de correções pontuais, cada uma com teste de regressão. Todas são
mudanças pequenas e locais: **não** alteram schema do banco, formato de
payload de sync nem UI. Não refatorar nada fora do que cada item pede.

Fora de escopo (ficam para um lote 2, dependem de decisão do dono do projeto):
bloqueio por PIN sem biometria, banco em texto puro no desktop, caminho do
banco do `syncd`, confirmação ao trocar de identidade, `updatedAt` em
`installment_plans`, CI.

## Itens

### 1. Valor com separador de milhar e sem centavos vira decimal

`lib/cli/nl_parser.dart`, `_extractAmount`. A regex aceita `1.500`
(`\d{1,3}(?:\.\d{3})+`), mas a normalização só remove os pontos quando também
há vírgula. Com ponto sozinho a string vai direto para `double.tryParse`:
`"aluguel 1.500"` → `1.5` → **150 centavos** em vez de 150000.

Comportamento esperado (pt-BR):

| Entrada | Centavos |
|---|---|
| `1.500` | 150000 |
| `12.000` | 1200000 |
| `1.234.567` | 123456700 |
| `1.500,50` | 150050 (já funciona, não pode regredir) |
| `50.00` | 5000 (ponto seguido de 1–2 dígitos continua decimal) |
| `50.5` | 5050 |
| `50,00` | 5000 |
| `1500` | 150000 |

Regra: sem vírgula, se o número casa com o padrão de milhar completo
(`^\d{1,3}(\.\d{3})+$`), os pontos são separadores de milhar e são removidos.
Qualquer outro uso de ponto continua sendo decimal.

Corrigir também o comentário logo acima do bloco, que hoje descreve o
comportamento errado.

### 2. Regras recorrentes e parcelamentos são aplicados antes da transação de que dependem

`lib/features/sync/data/services/sync_service.dart`, `_mergePriority`.
`recurring_rule` e `installment_plan` têm prioridade 2 e `transaction` cai no
`default` (3). Só que `_mergeRecurringRuleFromRemote` e
`_mergeInstallmentPlanFromRemote` retornam cedo quando a transação referenciada
(`base_transaction_id` / `origin_transaction_id`) não existe localmente. Num
pull em que a transação e a regra/plano chegam juntos (caso normal no primeiro
pareamento), a regra/plano é descartada e o cursor avança.

As FKs vão de `recurring_rules`/`installment_plans` **para** `transactions`
(`lib/core/database/tables/recurring_rules.dart:12`,
`installment_plans.dart:12`). Em `transactions`, `installmentPlanId` e
`recurringRuleId` são texto simples, sem FK — então aplicar a transação antes é
seguro.

Correção: `recurring_rule` e `installment_plan` passam a ter prioridade **maior
que a de `transaction`** (aplicados depois). `invoice` continua antes de
`transaction` (transações referenciam faturas). Atualizar o comentário acima
do `sort` em `pullRemoteChanges` para descrever a ordem completa.

### 3. Cartão de crédito cuja conta ainda não existe localmente falha na FK

Mesmo arquivo, `_mergeCreditCardFromRemote`: `accountId: Value(resolvedAccountId ?? '')`.
`credit_cards.account_id` é FK não-nula para `accounts` com `foreign_keys = ON`,
então `''` estoura constraint e o registro conta como `failed`.

Correção: seguir o padrão de `_mergeInvoiceFromRemote` — se `_fkOrNull('accounts', …)`
devolver `null`, registrar com `debugPrint` (mesmo estilo das mensagens
`[Sync] … ignorado: …` vizinhas) e `return`, sem tentar inserir.

### 4. Script de release imprime a chave privada na mensagem de erro

`scripts/publish_update.dart`, `_toHex`: o `throw ArgumentError('Formato de chave inválido: $key')`
interpola o valor de `BESTFIN_DEV_NOSTR_PRIVKEY`. Uma chave com quebra de linha
no fim, hex em maiúsculas ou prefixo `0x` cai nesse ramo e vai para o log
(inclusive do GitHub Actions).

Correção:
- aplicar `trim()` na entrada antes de qualquer checagem;
- aceitar hex de 64 caracteres em qualquer caixa, devolvendo em minúsculas;
- a mensagem de erro **nunca** contém o valor nem parte dele (nem tamanho) —
  apenas `Formato de chave inválido`.

`_toHex` é privada e está num script com `main`. Para testar sem executar o
script, extrair a função para um arquivo importável dentro de `scripts/`
(ex.: `scripts/src/nostr_key_format.dart`, função pública) e importá-la em
`publish_update.dart`. Verificar com `grep` se algum outro script em `scripts/`
tem cópia da mesma função e, se tiver, apontar para a versão extraída.

### 5. Restauração de backup confia no número de iterações gravado no arquivo

`lib/features/backup/domain/backup_crypto.dart`, `decrypt`: `iterations` é lido
do cabeçalho e passado direto ao PBKDF2. Um arquivo corrompido ou forjado com
`0xFFFFFFFF` trava o app por horas.

Correção: rejeitar valores fora de `100000..5000000` com `FormatException`
(mesma mensagem de "Arquivo de backup criptografado inválido."), **antes** de
derivar a chave. Os limites viram constantes privadas ao lado de `_iterations`
(210000, que precisa continuar dentro da faixa).

## Checklist

- [x] 1. `_extractAmount` trata ponto de milhar sem vírgula; comentário corrigido.
- [x] 1. Testes em `test/cli/nl_parser_test.dart` cobrindo todas as linhas da tabela do item 1.
- [x] 2. `_mergePriority` aplica `recurring_rule`/`installment_plan` depois de `transaction`; comentário do `sort` atualizado.
- [x] 2. Teste em `test/features/sync/sync_service_test.dart`: um único pull com transação + regra recorrente + plano de parcelamento que a referenciam, **sem** semear a transação localmente antes; os três existem no banco ao final.
- [x] 3. `_mergeCreditCardFromRemote` ignora (com log) cartão sem conta local.
- [x] 3. Teste: pull com cartão cuja conta não existe → `failed == 0`, nenhum cartão inserido; e pull com conta + cartão juntos → cartão inserido.
- [x] 4. Função de conversão de chave extraída, com `trim`, hex case-insensitive e erro sem o valor.
- [x] 4. Teste (em `test/scripts/`): hex minúsculo, hex maiúsculo, entrada com `\n` no fim, `nsec1…` válido, e entrada inválida cujo `toString()` do erro **não contém** a entrada.
- [x] 5. `decrypt` valida a faixa de iterações antes do KDF.
- [x] 5. Testes em `test/features/backup/backup_crypto_test.dart`: cabeçalho com iterações abaixo e acima da faixa lança `FormatException` rapidamente; round-trip normal continua passando.
- [x] `nix develop -c flutter analyze` sem erros novos e os arquivos de teste tocados passando.

## Validação

```bash
nix develop -c dart run build_runner build --delete-conflicting-outputs   # só se faltar código gerado
nix develop -c flutter analyze
nix develop -c flutter test test/cli/nl_parser_test.dart \
  test/features/sync/sync_service_test.dart \
  test/features/backup/backup_crypto_test.dart test/scripts
```
