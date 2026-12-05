---
type: Task
title: "Inteligência on-device sem LLM: categoria, favorecidos, recorrências, anomalias e insights"
description: "Sugestões e análises determinísticas, em Dart puro, sem modelo generativo: classificador de categoria por palavras, unificação de favorecidos, descoberta de recorrências e duplicatas, gasto fora do padrão, insights por template; mais um experimento com extrator de entidades (GLiNER) para comprovantes."
tags: [feature, ia, on-device, categorizacao, recorrencia, insights, sem-llm]
timestamp: 2026-11-10T19:00:00Z
status: in_progress
progress: 28/34
---

## 1. Objetivo

Dar ao app as funções "inteligentes" que valem a pena **sem** LLM generativo:
instantâneas, determinísticas, explicáveis, sem download de modelo e iguais em
Android, Linux, CLI e TUI.

O app já teve boa parte disso e perdeu em 04/07/2026, no commit `c3796c3`
(`feat: remove AI/LLM features`), que removeu junto com o LLM os serviços que
não dependiam dele (`naive_bayes_classifier.dart`,
`recurring_discovery_provider.dart`, `duplicate_detector_provider.dart`,
`insight_nlg_service.dart`). Esta tarefa os traz de volta como serviços de
domínio puros, com testes e critérios de qualidade medidos.

## 2. Princípios (valem para todos os itens)

1. **Sugere, nunca decide.** Nada aqui cria, altera, funde ou apaga dados sem
   ação explícita do usuário.
2. **Dart puro no domínio.** Cada serviço é uma função/classe sem Flutter, sem
   I/O e sem `DateTime.now()` interno (recebe `now`), como o
   `predictCategory` atual. Providers só orquestram.
3. **Zero dependência nova, zero schema novo, zero rede** nos itens A–E.
4. **Determinístico:** mesma entrada, mesma saída. Empates resolvidos por
   regra fixa (documentada), não por ordem de iteração.
5. **Silêncio é melhor que palpite ruim.** Abaixo do limiar de confiança, não
   sugerir.
6. **Fora da thread de UI** quando o histórico for grande (ver §9).
7. **Privacidade:** nenhum texto de descrição, nome ou valor em log; valores
   exibidos respeitam o modo privacidade já existente (`AmountDisplay`).
8. Tudo funciona igual em GUI, CLI e TUI — o que hoje é compartilhado
   (`predictCategory` é chamado em `quick_transaction_sheet.dart` e
   `cli_main.dart`) continua compartilhado.

## 3. Fora de escopo

- LLM generativo, chat, reescrita de texto por modelo.
- Embeddings e qualquer modelo neural **dentro do app** (o item F é só um
  experimento fora do app).
- Treinar modelo de documento com layout (LiLT/LayoutLM).
- Trocar o algoritmo de projeção de fluxo de caixa
  (`calculate_cashflow_projection.dart` fica como está).
- Recriar a tela "AI Dashboard" removida. As saídas entram nos lugares que já
  existem (formulário de lançamento, lista de recorrências, card de insight
  do dashboard).
- Fundir favorecidos automaticamente.

## 4. Estado atual (conferido no código)

- `lib/features/transactions/domain/usecases/predict_category.dart` — três
  sinais com decaimento de recência (meia-vida 30 dias): mesma entidade →
  descrição **idêntica** → categoria mais frequente do tipo. Não generaliza:
  "Uber *Trip 1234" e "Uber *Trip 9876" são descrições diferentes.
  Testes em `test/features/transactions/predict_category_test.dart`.
- `lib/core/database/tables/entities.dart` — favorecidos (`name`, `type`,
  `useCount`), sem nenhuma normalização ou detecção de quase-duplicados.
- `lib/features/recurring/` — regras recorrentes criadas à mão; a descoberta
  automática e o banner foram removidos.
- `lib/features/dashboard/presentation/widgets/insight_card.dart` — desde a
  remoção, mostra só as dicas de gamificação.
- `docs/tasks/27-template-nlg-insights.md` — marcada 4/6 no índice, mas todos
  os arquivos que cita (`lib/features/ai/...`) não existem mais.
- Código removido recuperável com `git show c3796c3^:<caminho>`. Serve de
  **referência**, não de cópia: aqueles providers misturavam regra e Riverpod
  e não tinham testes (exceto o NLG).

## 5. Itens

### A. Categoria por palavras da descrição

**Problema:** o segundo sinal do `predictCategory` exige descrição idêntica.

**Solução:** um classificador Naive Bayes multinomial sobre os *tokens* da
descrição, treinado em memória com o histórico do próprio usuário, inserido
como sinal intermediário:

```
entidade → descrição idêntica → palavras (novo) → frequência geral
```

Especificação:

- **Tokenização** (`tokenizeDescription`, função pura, reutilizada no item B):
  minúsculas; remover acentos; separar por qualquer não-alfanumérico;
  descartar tokens só de dígitos, tokens com menos de 2 caracteres e uma
  lista curta de palavras vazias (`de`, `da`, `do`, `em`, `no`, `na`, `para`,
  `com`, `e`, `a`, `o`, `pix`, `ted`, `pagamento`, `compra`, `ltda`, `sa`,
  `me`, `eireli`). Tokens que misturam letras e dígitos (`trip1234`) perdem
  os dígitos.
- **Treino:** só transações `isCompleted && isConfirmed`, com `categoryId`
  não nulo, do **mesmo tipo** (um modelo para despesa, outro para receita).
  Cada ocorrência pesa `0.5^(idadeEmDias/30)` — mesma constante do arquivo
  atual; reutilizar, não duplicar.
- **Modelo:** contagem ponderada por (categoria, token) + prior ponderado por
  categoria; suavização de Laplace com α = 1; cálculo em log.
- **Decisão:** sugerir a categoria de maior probabilidade somente se
  (a) pelo menos **um** token da descrição já foi visto no treino,
  (b) a probabilidade normalizada da melhor categoria é ≥ **0,60**, e
  (c) a categoria tem pelo menos **3** transações no treino.
  Caso contrário o sinal não opina e a cadeia segue para a frequência geral.
- **Empate:** vence a categoria com transação mais recente; persistindo, a de
  menor `id` (ordem lexicográfica).
- **Categorias arquivadas/excluídas** nunca são sugeridas.
- **API:** `predictCategory` mantém a assinatura atual; o classificador fica
  em `predict_category_by_tokens.dart` no mesmo diretório. Acrescentar uma
  variante que devolve também **qual sinal** decidiu
  (`entity | description | tokens | general`) para a UI e para o backtest.
- **Backtest embutido nos testes** (`evaluateCategoryPrediction`): função que
  percorre um histórico em ordem cronológica, prevê cada transação usando só
  as anteriores e devolve acerto e cobertura **por sinal**. Usada em teste
  com um histórico sintético versionado e disponível por um comando de
  depuração da CLI (`bestfin debug category-backtest`, só lê o banco, imprime
  só números agregados) para medir no banco real do usuário.

**Meta:** no histórico real do dono do projeto, o sinal de palavras deve
acertar ≥ **80%** das vezes em que opina, e a cobertura total (qualquer sinal
exceto `general`) deve subir em relação ao código atual. Registrar antes e
depois no arquivo da tarefa. Se a precisão ficar abaixo de 80%, subir o
limiar (b) até atingir, e registrar o valor final.

### B. Favorecidos parecidos

**Problema:** "MERCADO X LTDA", "Mercado X" e "mercado x " viram três
entidades.

**Solução:** função pura `findSimilarEntities(name, entities)` que devolve
candidatos ordenados por similaridade.

- **Normalização** do nome: `tokenizeDescription` + reordenação alfabética
  dos tokens + junção com espaço.
- **Similaridade:** igualdade após normalização = 1,0; senão coeficiente de
  Dice sobre **trigramas de caracteres** da forma normalizada.
- **Limiares:** ≥ 0,85 → "provavelmente o mesmo"; 0,70–0,85 → "parecido";
  abaixo → ignorar. Só comparar entidades do mesmo `type` (payee/payer).
- **Uso 1 — ao criar favorecido** (formulário de lançamento e importações):
  se existir candidato ≥ 0,85, oferecer "Usar *Mercado X* (já cadastrado)?"
  antes de criar. O usuário pode recusar e criar o novo.
- **Uso 2 — importação de comprovante (tarefa 82):** o `counterparty` extraído
  é resolvido por esta função; ≥ 0,85 pré-seleciona a entidade existente na
  revisão; abaixo disso, só mostra o nome lido.
- **Sem fusão** de entidades já existentes nesta tarefa.

### C. Recorrências e duplicatas

Dois serviços puros, com a UI de aviso reconstruída sobre eles.

**C1. Descoberta de recorrências** (`discoverRecurring(txs, existingRules, now)`):
- Janela: últimos **180 dias**, despesas e receitas concluídas, que **não**
  tenham `recurringRuleId` nem `installmentPlanId`.
- Agrupar por chave = entidade (quando houver) senão descrição normalizada
  (item A), + tipo.
- Grupo candidato: **≥ 3** ocorrências.
- Periodicidade: mediana dos intervalos entre ocorrências consecutivas,
  encaixada em semanal (7±1), quinzenal (14–16), mensal (28–31), bimestral
  (58–62), trimestral (88–93), anual (360–370). Fora dessas faixas: descartar.
- Regularidade: desvio absoluto mediano dos intervalos ≤ **20%** do período.
- Valor: mediana; "valor fixo" se o desvio absoluto mediano for ≤ 5% da
  mediana, senão "valor variável" (sugere a mediana e avisa).
- Confiança (0–1): combinação fixa e documentada de nº de ocorrências,
  regularidade e estabilidade de valor. Mostrar apenas ≥ **0,70**.
- Excluir grupos já cobertos por uma regra ativa (mesma entidade ou mesma
  descrição normalizada, mesma periodicidade).
- Saída: descrição, tipo, periodicidade, valor sugerido, categoria e conta
  mais frequentes do grupo, próxima data prevista, confiança.
- **UI:** banner na lista de recorrências ("Encontrei N lançamentos que
  parecem recorrentes"), abrindo uma lista onde cada item pode ser
  **transformado em regra** (abre o formulário de regra já preenchido, o
  usuário confirma) ou **dispensado**. Dispensa é persistida em
  `SharedPreferences` (lista de chaves) para não voltar a aparecer.

**C2. Possível duplicata** (`findPossibleDuplicates(candidate, txs)`):
- Mesma conta, mesmo tipo, mesmo valor, datas a até **2 dias** de distância,
  e (mesma entidade **ou** similaridade de descrição ≥ 0,70 pelo item B).
- Ignorar pares do mesmo `groupId`, do mesmo plano de parcelamento ou gerados
  pela mesma regra recorrente.
- **UI:** aviso não bloqueante ao salvar um lançamento ("Parece igual a
  *X* de dd/MM — salvar mesmo assim?") e nas telas de importação. Nunca
  impede salvar.
- A tarefa 82 (§7) reutiliza esta função para o caso sem identificador.

### D. Gasto fora do padrão

`detectSpendingAnomalies(txs, now)`, puro:

- **Por categoria, mês corrente vs. histórico:** total do mês até hoje
  comparado à mediana dos totais **até o mesmo dia do mês** nos 6 meses
  anteriores. Alerta se exceder a mediana em mais de **3 desvios absolutos
  medianos** e em pelo menos **R$ 50,00** e **30%**. Exige ≥ 3 meses com
  movimento na categoria.
- **Lançamento isolado:** despesa cujo valor excede mediana + **5** desvios
  absolutos medianos das despesas da mesma categoria nos últimos 180 dias
  (≥ 10 lançamentos na categoria).
- Saída tipada (categoria, valor atual, valor de referência, variação) — sem
  texto; o texto é do item E.
- Transferências, parcelas de financiamento e lançamentos de regra
  recorrente ficam de fora.

### E. Insights por template

Reconstituir o `InsightNlgService` (referência: `git show
c3796c3^:lib/features/ai/domain/services/insight_nlg_service.dart` e seu
teste) como serviço puro em `lib/features/dashboard/domain/` que transforma
**primitivos já calculados** em frases:

- Entradas: resumo do período (receita, despesa, saldo, variação contra o
  período anterior), maiores categorias, anomalias (item D), recorrências
  descobertas pendentes (item C1), orçamentos perto do limite (dados que os
  providers de orçamento já expõem).
- Saída: lista ordenada de insights `{tipo, severidade, texto, rota}` — no
  máximo **3** exibidos; prioridade: anomalia > orçamento > recorrência >
  resumo.
- Texto em pt-BR, por template com variações fixas escolhidas de forma
  determinística (por exemplo, pelo dia do mês), valores formatados pelo
  formatador de moeda do app e ocultados no modo privacidade.
- **UI:** o `insight_card.dart` do dashboard passa a mostrar esses insights;
  quando a lista vier vazia, mantém as dicas de gamificação atuais. Tocar num
  insight navega para `rota` (categoria, orçamento, lista de recorrências).
- Atualizar `docs/tasks/27-template-nlg-insights.md`: marcar como absorvida
  por esta tarefa e corrigir os caminhos de arquivo que não existem mais.

### F. Experimento: extrator de entidades para comprovantes (fora do app)

Objetivo: decidir, com números, se um extrator de entidades zero-shot
(GLiNER multilíngue) vale como **segundo estágio** da tarefa 82, acionado só
quando o extrator por regras marca baixa confiança.

- **Depende** do corpus da tarefa 82 (§12 daquela spec). Sem corpus, este
  item fica bloqueado.
- Script fora do app (Python, em `scripts/experiments/`, com dependências só
  no devShell — alteração em `flake.nix` exige aprovação do dono do projeto).
  Nada entra em `pubspec.yaml`.
- Entrada: o texto reconhecido de cada comprovante do corpus. Rótulos
  pedidos ao modelo: valor, data, favorecido, pagador, instituição,
  identificador da transação.
- Medir, por campo, acerto do extrator por regras, do GLiNER, e da
  combinação "regras; GLiNER só onde as regras têm baixa confiança". Medir
  também tamanho do modelo quantizado e tempo por comprovante em CPU.
- **Critério para seguir adiante** (abrir tarefa própria de integração via
  ONNX Runtime): a combinação melhora o acerto de **favorecido** em ≥ 10
  pontos percentuais ou o de **valor/data** em ≥ 3, **sem** introduzir nenhum
  valor errado onde as regras acertavam, com modelo ≤ 200 MB.
- Não atingiu: registrar os números e encerrar; a tarefa 82 fica só com
  regras.
- Entregável: relatório curto em `docs/okf/` com a tabela de resultados e a
  decisão. **Nenhuma integração no app nesta tarefa.**

## 6. Arquivos

```
lib/features/transactions/domain/usecases/
├── predict_category.dart                 (alterado: novo sinal, variante com origem)
├── predict_category_by_tokens.dart       (novo)
├── tokenize_description.dart             (novo)
├── find_possible_duplicates.dart         (novo)
└── evaluate_category_prediction.dart     (novo: backtest)
lib/features/transactions/domain/usecases/find_similar_entities.dart   (novo)
lib/features/recurring/domain/usecases/discover_recurring.dart         (novo)
lib/features/recurring/presentation/...                                (banner + lista de sugestões)
lib/features/dashboard/domain/detect_spending_anomalies.dart           (novo)
lib/features/dashboard/domain/insight_nlg_service.dart                 (novo)
lib/features/dashboard/presentation/widgets/insight_card.dart          (alterado)
lib/cli/...                                                            (comando debug category-backtest)
scripts/experiments/gliner_receipts/                                   (item F)
```

Se algum caminho não combinar com a organização real ao implementar, seguir a
organização existente e registrar a diferença — não criar estrutura paralela.

## 7. Interface

- Seguir o Design System e os componentes existentes; sem estilos ad-hoc.
- **Categoria sugerida:** o comportamento atual do Lançamento Rápido não muda
  (categoria pré-selecionada, substituída se o usuário escolher outra). Não
  há indicação visual nova obrigatória.
- **Banners e avisos** (itens B, C) usam o padrão de banner/aviso já usado no
  app; são sempre dispensáveis e nunca bloqueiam.
- Todos os textos em pt-BR.
- Cobrir tema claro e escuro, telefone e tela grande.
- **TUI/CLI:** categoria por palavras entra automaticamente via
  `predictCategory`. Descoberta de recorrências e insights **não** precisam
  de tela na TUI nesta tarefa.

## 8. Testes

Todos em Dart puro, sem banco quando possível.

- `tokenize_description_test.dart` — acentos, pontuação, dígitos, palavras
  vazias, tokens mistos, string vazia.
- `predict_category_by_tokens_test.dart` — generaliza entre descrições com
  token comum; respeita os três critérios de decisão; empate determinístico;
  ignora categoria arquivada; separa despesa de receita; recência pesa.
- `predict_category_test.dart` (existente) — continua passando sem mudança de
  expectativa; novos casos para a ordem dos quatro sinais e para a origem.
- `evaluate_category_prediction_test.dart` — histórico sintético versionado;
  o sinal de palavras atinge a meta nele; nenhuma previsão usa dados futuros.
- `find_similar_entities_test.dart` — os exemplos do §5.B; limiares; tipos
  diferentes não casam; ordem estável.
- `discover_recurring_test.dart` — mensal regular; mensal com valor variável;
  semanal; irregular (não sugere); menos de 3 ocorrências; já coberto por
  regra; parcelas e lançamentos de regra ignorados; próxima data.
- `find_possible_duplicates_test.dart` — casos positivos e cada exclusão.
- `detect_spending_anomalies_test.dart` — categoria acima do padrão;
  histórico insuficiente; variação pequena em reais não alerta; lançamento
  isolado.
- `insight_nlg_service_test.dart` — prioridade e limite de 3; texto
  determinístico para a mesma entrada; modo privacidade oculta valores;
  lista vazia.
- Widget tests: banner de recorrências (transformar em regra abre o
  formulário preenchido; dispensar persiste); card de insight (com insights,
  sem insights → dicas de gamificação).

## 9. Desempenho

- Medir com um histórico sintético de **20 mil** transações: treino do
  classificador + uma previsão em ≤ **50 ms**; `discoverRecurring` e
  `detectSpendingAnomalies` em ≤ **200 ms** cada, em máquina de
  desenvolvimento. Registrar os tempos.
- O modelo de palavras é montado uma vez por alteração do histórico (provider
  com cache), não a cada tecla.
- Acima de 5 mil transações, montar em isolate (`compute`).
- Descoberta de recorrências e anomalias rodam sob demanda (ao abrir a tela /
  o dashboard) e ficam em cache até o histórico mudar.

**Medições (Fase 4, `flutter test`, histórico sintético de 20 mil):**
- `detectSpendingAnomalies`: ~82–92 ms (limite 200 ms).
- `discoverRecurring`: ~125–144 ms após aquecimento (limite 200 ms; registro
  da Fase 3; o primeiro aquecimento fica em ~210–260 ms).

## 10. Fases e entrega

Cada fase é um commit/PR próprio, com `flutter analyze` sem erros e os testes
da fase passando.

| Fase | Itens | Depende de |
|---|---|---|
| 1 | A (tokenização, classificador, backtest, comando de depuração) | — |
| 2 | B (favorecidos parecidos) | 1 (tokenização) |
| 3 | C (recorrências e duplicatas) | 2 |
| 4 | D + E (anomalias e insights) | 3 |
| 5 | F (experimento GLiNER) | corpus da tarefa 82 |

## 11. Riscos

| Risco | Mitigação |
|---|---|
| Sugestão de categoria errada vira hábito | Limiar de confiança + meta de 80% medida no banco real; abaixo disso o sinal se cala |
| Banner de recorrência vira ruído | Confiança ≥ 0,70, dispensa persistida, nada automático |
| Aviso de duplicata irrita em compras repetidas legítimas | Não bloqueante; exclusões de grupo/parcelas/regras |
| Histórico grande trava a UI | Cache + isolate + limites medidos (§9) |
| Limiar afinado só para um usuário | Limiar são constantes nomeadas num lugar só; backtest disponível pela CLI |
| GLiNER fraco em pt-BR | É experimento com critério de saída; nada depende dele |

## 12. Checklist

### Fase 1 — categoria por palavras
- [x] `tokenizeDescription` + testes.
- [x] Classificador por tokens (treino ponderado por recência, Laplace, log) + testes.
- [x] Critérios de decisão (token visto, ≥ 0,60, ≥ 3 transações) e desempate determinístico.
- [x] Integração em `predictCategory` como terceiro sinal; variante que devolve a origem.
- [x] Testes existentes de `predictCategory` passam sem alterar expectativas.
- [x] `evaluateCategoryPrediction` + teste com histórico sintético.
- [x] Comando `bestfin debug category-backtest` (só leitura, só agregados).
- [ ] Backtest no banco real: números antes/depois registrados; limiar final registrado. **Pendente: depende de rodar `bestfin debug category-backtest` no banco real do dono.**
- [x] Cache do modelo no provider; isolate acima de 5 mil transações; tempos medidos. Medido (20 mil tx sintéticas): treino 143 ms, previsão 0,04 ms; discoverRecurring ~121–145 ms (limite 200 ms).

### Fase 2 — favorecidos parecidos
- [x] `findSimilarEntities` (normalização, Dice de trigramas, limiares) + testes.
- [x] Oferta de favorecido existente ao criar um novo no formulário de lançamento.
- [x] Ponto de uso exposto para a importação de comprovantes (tarefa 82).

### Fase 3 — recorrências e duplicatas
- [x] `discoverRecurring`: agrupamento e periodicidade + testes.
- [x] `discoverRecurring`: regularidade, valor, confiança, exclusões, próxima data + testes.
- [x] Banner e lista de sugestões na tela de recorrências.
- [x] "Transformar em regra" abre o formulário preenchido; nada é criado sem confirmação.
- [x] Dispensa persistida.
- [x] `findPossibleDuplicates` + testes.
- [x] Aviso não bloqueante ao salvar lançamento.
- [x] Widget tests do banner.

### Fase 4 — anomalias e insights
- [x] `detectSpendingAnomalies` por categoria + testes.
- [x] `detectSpendingAnomalies` por lançamento isolado + testes.
- [x] `InsightNlgService`: entradas tipadas, prioridade, limite de 3.
- [x] Templates pt-BR determinísticos; modo privacidade.
- [x] `insight_card.dart` mostra insights e mantém as dicas como fallback; navegação por rota.
- [x] Testes do serviço e widget test do card.
- [x] Tempos de `discoverRecurring` e `detectSpendingAnomalies` medidos (§9).
- [x] Tarefa 27 atualizada (absorvida; caminhos corrigidos).

### Fase 5 — experimento GLiNER
- [ ] Script em `scripts/experiments/` rodando sobre o corpus da tarefa 82.
- [ ] Tabela: regras × GLiNER × combinação, por campo; tamanho e tempo.
- [ ] Decisão registrada conforme o critério do §5.F.

### Encerramento
- [ ] `docs/okf/features/llm.md` corrigido: hoje descreve `lib/features/llm/` como implementado, mas a pasta foi removida em `c3796c3`.
- [ ] Conceito OKF novo ou atualizado descrevendo os serviços desta tarefa, seus limiares e as metas medidas; entrada em `docs/okf/log.md`.
- [x] `CHANGELOG.md` (`## Unreleased`) e linha em `docs/tasks/index.md`.

## 13. Critérios de aceitação

1. No Lançamento Rápido e no `bestfin add`, uma descrição **nova** que
   compartilha palavras com lançamentos anteriores recebe a categoria certa;
   com descrição sem nenhuma palavra conhecida, o comportamento é o de hoje.
2. No banco real, o sinal de palavras acerta ≥ 80% quando opina, e os números
   antes/depois estão registrados na tarefa.
3. Ao digitar um favorecido quase igual a um existente, o app oferece o
   existente e não cria duplicado sem o usuário querer.
4. Três ou mais lançamentos mensais regulares sem regra geram uma sugestão de
   recorrência; transformá-la em regra exige confirmação; dispensá-la é
   definitivo.
5. Salvar um lançamento igual a outro recente mostra aviso, e é possível
   salvar mesmo assim.
6. O card de insight do dashboard mostra até três insights reais, respeita o
   modo privacidade e volta às dicas quando não há o que dizer.
7. Nenhum item cria, altera ou apaga dados sem ação do usuário.
8. Nenhuma dependência nova em `pubspec.yaml`, nenhuma mudança de schema,
   nenhuma chamada de rede.
9. Limites de tempo do §9 atingidos e registrados.
10. O experimento do item F termina com uma decisão escrita, com números.
11. `nix develop -c flutter analyze` sem erros e a suíte de testes passando.
