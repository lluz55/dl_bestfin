# Changelog

## Unreleased

### Adicionado
- Busca de transações por texto (descrição, notas, favorecido, categoria e valor; sem diferenciar caixa nem acento) na barra de filtros, último filtro lembrado entre sessões, filtros salvos nomeados e busca global (`/search`, Ctrl+K no desktop) por transações, contas, cartões, categorias e telas (tarefa 85).
- Regras de categorização do usuário ("descrição contém X → categoria Y"), com prioridade, teste e aplicação às transações existentes; têm precedência sobre a sugestão estatística no lançamento rápido, no formulário e nas importações, e são sincronizadas entre dispositivos (tarefa 86).
- Importação de extrato bancário OFX e CSV com mapeamento de colunas, revisão obrigatória e deduplicação por identificador do banco ou hash, com "provável duplicata" sinalizada (tarefa 87). Entrada em Mais › Automação.
- Desfazer exclusão de transações nas listas (exclusão em massa e simples), detalhes técnicos copiáveis no erro do dashboard e rota de edição por id (`/transaction/edit?id=...`) (tarefa 84).
- Importação de comprovantes por foto, captura de tela e PDF escaneado (tarefa 82): OCR **no dispositivo** (Google ML Kit, modelo latino empacotado; só Android), extrator genérico de comprovante (valor, data, tipo, favorecido, instituição e ID Pix) independente de banco, revisão obrigatória com edição de valor/data/tipo, destaque "Confira" nos campos de baixa confiança, aviso de duplicata por identificador do comprovante e conta obrigatória (nunca criada automaticamente a partir de OCR). Compartilhar imagem ou PDF de outro app abre direto o fluxo de importação. Nenhuma permissão nova no Android.
- Categoria sugerida pelas palavras da descrição (Naive Bayes sobre o seu próprio histórico), sinal intermediário no Lançamento Rápido e no `bestfin add`; `bestfin debug category-backtest` mede acerto e cobertura no banco local (só agregados).
- Favorecidos parecidos: ao criar um favorecido quase igual a um existente, o app oferece o já cadastrado.
- Sugestões de recorrência descobertas do histórico (banner na lista de recorrências, "transformar em regra" com confirmação, dispensa persistida) e aviso não bloqueante de possível duplicata ao salvar um lançamento.
- Card de insight do dashboard com até 3 insights por template (gasto fora do padrão, orçamento, recorrências, resumo do período), com modo privacidade; sem insights, volta às dicas de gamificação.
- Estado de erro padronizado (`AppErrorState`) em todas as telas: mensagem amigável, "Tentar Novamente" e bloco "Detalhes técnicos" expansível e copiável (caminhos de arquivo redigidos), no lugar de `Text('Erro: $e')` (tarefa 92).
- Formulário de transação: `Ctrl+Enter` salva e o rodapé mostra o que falta ("Falta: valor, categoria…") em vez de apenas desabilitar o botão (tarefa 92).
- Indicador "Dividida em categorias" nas listas de transações (tile da lista, faturas e `StaggeredTransactionList`) — fecha o backlog da tarefa 31.
- Tamanho do texto configurável no app (Pequeno / Padrão / Grande / Maior) em Configurações › Aparência, aplicado por cima da escala de fonte do sistema (tarefa 92).

- TUI: campos de data e valor com máscara reativa — data `dd/mm/aaaa` preenchida conforme digita (6 dígitos lidos como `20aa`, 4 completam o ano atual, Enter vazio mantém a data inicial ou hoje, placeholder com a data de hoje) e valor `0,00` preenchido da direita para a esquerda com separador de milhar (`123456` → `1.234,56`), continuando do valor existente ao editar; nos dois, só dígitos, cursor fixo no fim e zero recusado (exceto campo intocado com valor inicial)
- syncd: removido `Requires=sops-install-secrets.service` (em host que instala os secrets no initrd, como o n100, essa unit não existe e o start falhava silencioso, deixando a unit `inactive (dead)`); `after` segue e `AssertPathExists` falha explícito se faltar o secret
- TUI/GUI: `--use-syncd` usa a identidade do daemon que roda na mesma máquina (descobre o `--key-file` pela unit `bestfin-syncd.service`, cai no secret sops-nix e ativa em memória, sem IPC); módulo ganhou `sops.shareWithUsers` (secret `0440` no grupo do serviço)
- TUI: `bestfin tui --key-file <arquivo>` (ou `BESTFIN_SYNC_KEYFILE`) ativa a identidade de sync do key-file (nsec1…/BESTFIN:1/mnemônico/SOPS) sem gravar no secure storage — mesmo caminho do `syncd`
- TUI: o **menu principal** (primeira tela do `bestfin tui`) e o **Painel** ganharam os atalhos do FAB da GUI — `n` = novo lançamento (formulário completo, com sugestões do histórico) e `b` = lançar em lote, ambos delegando para `TransactionsScreen` para não duplicar formulário nem parser
- TUI: lançamento em lote com paridade de campos da GUI — tipo do lote (receita/despesa/transferência) e conta compartilhados, descrição/valor/data/**categoria** por linha (`descrição; valor[; data][; categoria]`), transferência exigindo conta de destino e revisão em tabela antes de salvar; entrada guiada (nome → valor, lançamento ecoado abaixo do prompt) sem perder o modo colar com `;`; data do lote compartilhada (Enter = hoje) sobrescrevível por linha com `dd/mm/aaaa`
- Identidade raiz em `nsec1…` (NIP-19): `bestfin keygen` gera uma identidade nova com raiz nsec (stdout = uma linha `nsec1…`; stderr = npub/pubkey e o aviso de backup único), e a GUI/TUI criam, importam e pareiam por nsec. Identidades antigas (mnemônico BIP39 de 24 palavras / payload `BESTFIN:1:<hex>`) continuam funcionando com a mesma pubkey e o mesmo QR
- `bestfin keygen` (e `nix run .#keygen`) imprime `nsec:`, `npub:` e `pubkey:` (hex) no stdout — o keypair inteiro do mesmo par, com stderr só para o aviso de backup único; a saída salva em arquivo (`bestfin keygen > sync.key`) é aceita inteira como `--key-file` do `syncd`, porque o `nsec1…` é procurado em qualquer ponto do conteúdo
- Módulo NixOS `services.bestfin-syncd` para o daemon headless: usuário de sistema, SQLite em `/var/lib/bestfin-syncd`, `xvfb-run` + Mesa `llvmpipe` e hardening do unit; key-file em texto plano via `sops-nix` (`sops.secrets`) ou cifrado com SOPS lido pelo próprio daemon (`sops.enable`/`sops.ageKeyFile`)
- `docs/okf`: conceitos de identidade de sync e do módulo NixOS do syncd; tasks 63 e 64

### Corrigido
- Atalho "Painel IA" das Ações rápidas do dashboard apontava para a rota `/ai`, removida junto com o LLM do app — substituído por "Orçamento" (`/budgets`) (tarefa 92).
- TUI: importar identidade num host sem keyring/Secret Service não estoura mais com `Null check operator used on a null value` (falha do `flutter_secure_storage`); a identidade fica válida só na sessão e a tela avisa
- Banco corrompido/truncado (restauração interrompida, cópia parcial) agora é detectado antes de abrir (`inspectSqliteFile`: assinatura, tamanho mínimo e page size) e posto de quarentena em `<banco>.corrupt-<timestamp>`, em vez de estourar `SqliteException(26): file is not a database` no primeiro acesso — vale para o app, a CLI/TUI e o `syncd`
- Restauração de backup rejeita arquivos truncados com `FormatException` antes de sobrescrever o banco ativo
- `parseIdentity` traduz nsec com escalar inválido (checksum válido, chave sem pubkey secp256k1) em `FormatException` em vez de `TypeError`
- O caminho do banco não é mais impresso em log de quarentena (`DbEncryption`)
- Testes de backup não escrevem mais no banco real do usuário: `BackupDatabaseUseCase` aceita o diretório de documentos injetado (default `getAppDocumentsDirectory`), porque no Linux esse helper ignora o `PathProviderPlatform` fake e o restore caía em `~/Documents/bestfin.sqlite`
- `nix run .#bestfin`/`.#tui` não abortam mais com exit 141 quando há 2+ arquivos-fonte mais novos que o bundle (`find | head -n1` levava SIGPIPE sob `set -o pipefail`; agora é `find -print -quit`)

### Alterado
- Performance e visual (tarefa 84): fontes Inter e Fira Code empacotadas no app (sem download em runtime), tema memoizado, inicialização em paralelo, dashboard com lista lazy e skeletons no carregamento, troca de período sem spinner em tela cheia, tile de transação com um único selo legível sobre o ícone e rótulos de acessibilidade; `mcp_toolkit` só inicializa em debug.
- Banco: schema v26 (tabela `categorization_rules` e coluna `transactions.externalId`).
- APK Android: o ML Kit adiciona bibliotecas nativas por arquitetura; o APK universal cresceu ~30 MiB (arm64 por arquitetura: ~58 MiB). Regras de R8 (`proguard-rules.pro`) ignoram os idiomas opcionais do ML Kit não empacotados.
- Módulo NixOS `services.bestfin-syncd`: a identidade via `sops-nix` passa a ser o **default** — `sopsSecret` (`"nostr/dl-bestfin-syncd"`) declara o secret sozinho, o caminho vem do `path` do secret e `keyFile` (`null` por default) fica para o modo manual. O unit ganha `After=sops-install-secrets.service` sempre, `Requires=` quando a chave vem do sops-nix e `AssertPathExists=` no `[Unit]` (antes estava em `[Service]`, onde o systemd o ignorava e o serviço subia sem chave); com `enable = true` e sem a entrada no `secrets.yaml`, é a ativação do `sops-install-secrets` que falha. O secret documentado antes era `nostr/dl-bestfin` — migre o nome ou aponte `sopsSecret` para ele

## v1.0.14 (2026-07-12)

### Corrigido
- `kDeveloperNostrPubkey` corrompido em `app_info.dart` (continha texto de log do Nix/Dart concatenado à chave hex) — corrigido para o valor correto
- `scripts/release.sh`: extração da pubkey convertida de npub→hex agora ignora ruído de stdout (`dart run` pode imprimir "Running build hooks..." antes do resultado)

### Alterado
- Release passa a ser **100% local**: `scripts/release.sh` agora compila Android/Linux, cria o GitHub Release e publica a notificação Nostr diretamente na máquina do dev (usando os secrets decifrados via SOPS), sem depender do GitHub Actions
- `.github/workflows/release.yml` não dispara mais automaticamente no push de tag — vira fallback manual (`workflow_dispatch`), usado via `scripts/release-ci.sh`

## v1.0.13 (2026-07-12)

### Adicionado
- Gerenciamento de segredos locais via SOPS + age: `secrets.enc.yaml` criptografado pode ser versionado no Git; o `shellHook` do `flake.nix` descriptografa automaticamente para `.env` e `android/key.properties` ao entrar no `nix develop` (usa chave `age` em `~/.config/sops/age/keys.txt` ou converte a chave SSH local via `ssh-to-age`)
- Suporte a descriptografia da keystore Android binária (`android/bestfin-release.enc.jks` → `android/bestfin-release.jks`) via SOPS
- Pacotes `sops`, `age` e `ssh-to-age` no devShell padrão (`flake.nix`)
- `.sops.yaml` com as regras de criptografia (chave `age` autorizada para `secrets.enc.yaml` e a keystore)
- Guia `docs/okf/development/secrets-sops.md` documentando o fluxo de configuração, criptografia e pitfalls comuns do SOPS

### Alterado
- `AGENTS.md` §3.4 (nova): proíbe explicitamente o uso de `Co-authored-by` (ou similar) em mensagens de commit geradas por agentes de IA
- `AGENTS.md`: seção de Otimização de Performance renumerada de §3.4 para §3.5

## v1.0.12 (2026-07-12)

### Adicionado
- Widget `SectionHeader` compartilhado (padronização visual em todo o app)
- Widget `NameWithOptionalBadges` que prioriza nome da categoria sobre tags ao truncar
- Widget `AnimatedDetailPanel` para transições suaves em painéis de detalhe
- Seção "Sobre" no menu Mais com versão, changelog integrado, política de privacidade e licenças
- Banner de atualização disponível com download direto no menu Mais
- CI/CD pipeline de release via GitHub Actions com build Android e Linux
- `devShells.ci` no flake.nix (shell enxuto para compilação no CI)
- Script `scripts/extract_changelog.sh` para extração de notas de release
- CHANGELOG.md adicionado como asset do Flutter (exibido no app)
- Colaboração (grupos familiares) e sincronização realocadas nas Configurações

### Melhorado
- Cores hardcoded substituídas por `ColorScheme` do tema em donut_chart, goal_celebration, portfolio, insight_card e more_screen
- Padronização de `Theme.of(context)` → `context.colorScheme`/`context.textTheme` via extension em múltiplas telas
- `more_screen.dart` migrado para `ConsumerWidget` com seções dinâmicas
- Painel de detalhe master-detail no More usa `AnimatedDetailPanel` em vez de `KeyedSubtree`
- `scripts/release.sh` simplificado: só bump + tag + push (build/release delegado ao CI)
- `settings_screen.dart` reorganizado: removeu Sobre/Ajuda, adicionou Sincronização

### Removido
- Telas de Sincronização e Grupos familiares do menu Mais (movidas para Configurações)
- Widget `_UpdateAvailableTile` do settings_screen (movido para More como footer)
- Classes `_SectionHeader` duplicadas em more, settings e sync_settings

### Documentação
- `AGENTS.md` seção 6 reescrita com fluxo de release CI/CD
- `docs/okf/development/releases.md` atualizado com pipeline de CI/CD
- `.gitignore` adicionado `android/key.properties` e `*.jks`

## v1.0.11 (2026-07-11)

### Corrigido
- Erro de encoding com caracteres UTF-8 (═, ─) no script de release
- Avisos de pacotes desatualizados suprimidos durante o build

### Melhorado
- Script release.sh mais robusto: validações pós-sed, trap de erro, dry-run confiável
- Build logs filtrados para remover ruído de versões de pacotes

## v1.0.10 (2026-07-11)

### Adicionado
- Orçamento mensal com múltiplas categorias e rollover automático (Task 29)
- Modelo renovado de insights financeiros e sistema de badges (gamificação)
- Painel de detalhe de categoria com visão aprofundada
- Widget visual de conta e reformulação completa das telas de contas
- Modal informativo centralizado para páginas (info modal)
- ReportCardPair: widget que coloca cards lado a lado em telas largas
- Geração de par de chaves Nostr (scripts/generate_keypair.dart)
- Suporte a chaves bech32 (nsec/npub) nos scripts de release e notificação
- Script release.sh com auto-bump de versão (patch/minor/major)

### Melhorado
- Layouts adaptativos e refinamentos em telas grandes (tablet/desktop)
- Padronização do chrome dos modais bottom sheet em todo o app
- Refatoração dos widgets de gráfico para responsividade (bar, donut, line, heatmap, treemap, sankey, waterfall)
- Fluxo de release automatizado com extração de notas do CHANGELOG.md

### Documentação
- Protocolo OKF para agentes de IA (docs/okf/)
- Guia de performance e otimização no AGENTS.md

## v1.0.9 (2026-07-11)

### Adicionado
- Layouts responsivos para tablet e desktop em telas de Transações, Relatórios e Mais
- Transições de página adaptativas: NoTransitionPage em telas médias+ (tablet/desktop)

### Melhorado
- Widgets de gráfico ajustados para layouts grandes (constrained width, responsive design)
- Experiência de navegação em telas wide screen otimizada

### Corrigido
- Ajustes de UI para telas grandes (Task 47)

## v1.0.8 (2026-07-10)

### Adicionado
- Versão do app exibida em Configurações › Sobre
- Carrossel de cartões na Home com indicadores de página
- Drill-down de categoria nos gráficos da Dashboard (toque para filtrar)
- Categoria pai/filho exibida em gráficos e componentes

### Melhorado
- Agregação do dashboard em isolate (Task 50)
- Badges sem full-scan da história de transações
- Ação principal no AppBar (FAB principal)
- Remoção de FABs secundários

### Segurança
- Notificações de atualização via Nostr (Task 48)

## v1.0.7 (2026-07-09)

### Adicionado
- Criptografia em repouso com SQLCipher (Android/iOS)
- Backup cifrado no formato .bfenc
- Script de release automatizado (scripts/release.sh)
- Notificações de atualização via Nostr

### Segurança
- allowBackup=false
- Regras de backup excluindo DB, arquivos e preferências
- Hardening de sync/backup

## v1.0.6 (2026-07-08)

### Melhorado
- Período global na Home
- Otimizações na camada de dados (Tasks 44, 45)

## v1.0.5 (2026-07-10)

### Adicionado
- Restauração de backup direto do onboarding (Task 41)
- Tutorial ampliado e atalhos na sidebar (Task 42)
- Agrupamento de lançamentos e exclusão em massa na lista de transações (ext. Task 38)
- Relatório em PDF com gráficos e insights (Tasks 14, 40, 43)

### Corrigido
- Correções de exportação e versionamento de backup
- Limpeza do header

## v1.0.4 (2026-07-09)

### Adicionado
- Lançamento em massa de transações (Task 38)
- Perfil de usuário (Task 39)

## v1.0.3 (2026-07-08)

### Corrigido
- "Apagar todos os dados" deixou de bloquear a interface (spinner infinito)

## v1.0.2 (2026-07-07)

### Adicionado
- Fluxo de onboarding e seleção de tema (Tasks 35-37)

### Corrigido
- Correções de UX em relatórios e no lançamento de transações

## v1.0.1 (2026-07-06)

### Adicionado
- Status pendente/confirmado em transações, com orçamento e fluxo de caixa projetados
- Valores pendentes exibidos nos gráficos de categoria, mensal e da dashboard
- Notificações locais e lembretes agendados
- Predição de categoria ao lançar transações
- Tutorial guiado no onboarding
- Fluxo de recuperação de cliente com criptografia

### Melhorado
- Padronização dos estilos visuais de botão em todo o app (Task 34)
- Agregação do fluxo de caixa e do gráfico de barras sem ordenar todo o histórico de transações
- Debounce e autodispose no autocomplete e na predição de categoria
- Layouts responsivos e modais adaptativos

### Alterado
- Sincronização migrada do backend Go para transporte serverless via Nostr

### Removido
- Funcionalidades de IA/LLM local
- Servidor backend em Go

## v1.0.0 (2026-06-04)

Primeira versão pública.

### Destaques
- Lançamentos com recorrência, parcelamento, transferências, duplicação e sugestões
- Cartões de crédito com faturas e planos de parcelamento
- Categorias hierárquicas (pai/filho com aninhamento arbitrário) e ícones personalizáveis
- Metas de economia com progresso, contribuições e metas recorrentes
- Investimentos (acompanhamento de carteira) e financiamentos (amortização SAC/Price)
- Relatórios com gráficos financeiros e importação de extratos em PDF
- Backup e restauração locais
- Gamificação: streaks, badges e sistema de XP
- Widgets personalizáveis na Home e atalhos configuráveis
- Sincronização entre dispositivos com fila offline