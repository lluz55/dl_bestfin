import 'dart:async';
import 'dart:io';

import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/database/app_database.dart';
import 'package:bestfin/core/database/db_file_validation.dart';
import 'package:bestfin/core/intelligence/data/system_one_config.dart';
import 'package:bestfin/features/categorization_rules/data/repositories/categorization_rule_repository.dart';
import 'package:bestfin/features/categorization_rules/domain/models/categorization_rule.dart';
import 'package:bestfin/features/sync/data/services/nostr_sync_service.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';
import 'package:bestfin/features/sync/data/services/sync_service.dart';
import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';
import 'package:bestfin/features/transactions/domain/usecases/get_quick_suggestions.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/domain/usecases/predict_category.dart';
import 'package:bestfin/features/transactions/domain/usecases/create_transaction.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;

import 'package:bestfin/cli/category_backtest.dart';
import 'package:bestfin/cli/db_path_resolver.dart';
import 'package:bestfin/cli/llm_bridge.dart';
import 'package:bestfin/cli/ocr_dump.dart';
import 'package:bestfin/cli/nl_parser.dart';
import 'package:bestfin/cli/parse_result.dart';
import 'package:bestfin/cli/syncd_identity.dart';
import 'package:bestfin/cli/syncd_keys.dart';
import 'package:bestfin/cli/sync_daemon.dart';
import 'package:bestfin/cli/system_one_transaction_refiner.dart';
import 'package:bestfin/cli/tui/context.dart';
import 'package:bestfin/cli/tui/term.dart';
import 'package:bestfin/cli/tui/tui_app.dart';
import 'package:bestfin/cli/tui/tui_runner.dart';

/// Entrypoint do modo CLI/TUI — chamado por `main()` antes do `runApp`.
///
/// Retorna exit code (0 = sucesso).
Future<int> runCli(List<String> args) async {
  // Parsing simples de args: `bestfin add "frase" [--db PATH]` ou `bestfin tui`
  if (args.isEmpty) {
    _printHelp();
    return 0;
  }

  // Normaliza: primeiro arg é subcomando
  final cmd = args.first.toLowerCase();

  // --help global
  if (cmd == '--help' || cmd == '-h' || cmd == 'help') {
    _printHelp();
    return 0;
  }

  // Extrai --db/--key-file (podem estar em qualquer posição)
  String? dbOverride;
  String? keyFileOverride;
  var useSyncdIdentity = false;
  final filtered = <String>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--db' && i + 1 < args.length) {
      dbOverride = args[i + 1];
      i++;
    } else if (args[i].startsWith('--db=')) {
      dbOverride = args[i].substring(5);
    } else if (args[i] == '--key-file' && i + 1 < args.length) {
      keyFileOverride = args[i + 1];
      i++;
    } else if (args[i].startsWith('--key-file=')) {
      keyFileOverride = args[i].substring(11);
    } else if (args[i] == '--use-syncd') {
      useSyncdIdentity = true;
    } else {
      filtered.add(args[i]);
    }
  }

  if (filtered.isEmpty) {
    _printHelp();
    return 0;
  }

  final sub = filtered.first.toLowerCase();
  final phraseParts = filtered.length > 1 ? filtered.sublist(1) : <String>[];
  final phrase = phraseParts.join(' ').trim();

  // add --help
  if (sub == 'add' && (phrase == '--help' || phrase == '-h')) {
    _printAddHelp();
    return 0;
  }

  switch (sub) {
    case 'add':
      if (phrase.isEmpty) {
        return _runTuiWizard(dbOverride: dbOverride);
      } else {
        return _runAddPhrase(phrase, dbOverride: dbOverride);
      }
    case 'tui':
      return _runFullTui(
        dbOverride: dbOverride,
        area: phrase,
        keyFile: keyFileOverride,
        useSyncd: useSyncdIdentity,
      );
    case 'sync':
      return _runSyncOnce(dbOverride: dbOverride, extra: phraseParts);
    case 'syncd':
      return _runSyncDaemon(
        dbOverride: dbOverride,
        keyFile: keyFileOverride,
        extra: phraseParts,
      );
    case 'pair':
      return _runPair(
        dbOverride: dbOverride,
        keyFile: keyFileOverride,
        extra: phraseParts,
      );
    case 'keygen':
      if (phraseParts.isNotEmpty) {
        stderr.writeln('keygen: este comando não aceita argumentos.');
        return 2;
      }
      return runKeygen();
    case 'debug':
      return _runDebug(phraseParts, dbOverride: dbOverride);
    default:
      stderr.writeln('Comando desconhecido: $sub');
      _printHelp();
      return 2;
  }
}

/// Resolve de onde a TUI tira a identidade de sync.
///
/// Prioridade: `--key-file` → `BESTFIN_SYNC_KEYFILE` → identidade do `syncd`
/// desta máquina (descoberta na unit) quando legível. Com [useSyncd] a ausência
/// vira erro explícito em vez de seguir sem identidade.
Future<(String?, String?)> _resolveTuiIdentityPath({
  String? keyFile,
  required bool useSyncd,
}) async {
  final explicit = keyFile ?? Platform.environment['BESTFIN_SYNC_KEYFILE'];
  if (explicit != null && explicit.trim().isNotEmpty) {
    return (explicit.trim(), null);
  }

  final lookup = await lookupSyncdIdentity();
  if (lookup.path != null) {
    stderr.writeln('tui: usando a identidade do syncd desta máquina.');
    return (lookup.path, null);
  }

  if (useSyncd) {
    if (lookup.unreadablePath != null) {
      return (
        null,
        'tui: o secret do syncd existe (${lookup.unreadablePath}) mas seu '
            'usuário não tem permissão de leitura.\n'
            'Se o grupo bestfin-syncd foi adicionado agora, entre num novo '
            'login (ou rode `newgrp bestfin-syncd`) para ele valer nesta sessão.',
      );
    }
    return (
      null,
      'tui: --use-syncd não encontrou o key-file do syncd nesta máquina.\n'
          'Confira `systemctl status bestfin-syncd` e se o secret é legível\n'
          'pelo seu usuário (no NixOS: '
          'services.bestfin-syncd.sops.shareWithUsers).',
    );
  }
  return (null, null);
}

/// Garante um arquivo de banco utilizável: cria um vazio quando ainda não
/// existe. Sem isso a CLI/TUI exigiria abrir a GUI uma vez só para o drift
/// criar o schema — justamente o caso de uso headless (SSH, systemd). As
/// migrations rodam na primeira abertura.
bool _ensureDbFile(String dbPath) {
  final file = File(dbPath);
  if (file.existsSync()) return true;
  try {
    final dir = Directory(p.dirname(dbPath));
    if (!dir.existsSync()) dir.createSync(recursive: true);
    file.createSync();
    stderr.writeln(
      'Banco novo criado em $dbPath (nenhum banco anterior encontrado).',
    );
    return true;
  } on FileSystemException catch (e) {
    stderr.writeln('Não foi possível criar o banco em $dbPath: ${e.message}');
    return false;
  }
}

/// Abre a TUI completa — todas as áreas do app pelo terminal.
///
/// [area] opcional pula direto para uma tela (`bestfin tui metas`).
Future<int> _runFullTui({
  String? dbOverride,
  String area = '',
  String? keyFile,
  bool useSyncd = false,
}) async {
  final dbPath = resolveBestfinDbPath(override: dbOverride);
  if (!_ensureDbFile(dbPath)) return 1;

  // Identidade: `--key-file`/`BESTFIN_SYNC_KEYFILE` têm prioridade; sem eles,
  // usa a identidade do `syncd` desta mesma máquina (lê o arquivo que a unit
  // aponta), sem gravar nada no secure storage.
  final (keyPath, identityError) = await _resolveTuiIdentityPath(
    keyFile: keyFile,
    useSyncd: useSyncd,
  );
  if (identityError != null) {
    stderr.writeln(identityError);
    return 1;
  }
  if (keyPath != null) {
    final material = await readIdentityKeyFile(keyPath);
    if (material == null) {
      stderr.writeln(
        'tui: arquivo de chave ilegível ou sem identidade válida (nsec1…, '
        'BESTFIN:1:<hex> ou mnemônico de 24 palavras; texto plano ou SOPS).',
      );
      return 1;
    }
    NostrSyncService.inMemoryIdentityOverride = material;
  }

  AppDatabase? db;
  try {
    db = _openDb(dbPath);
    final ctx = TuiContext(db, dbPath: dbPath);
    final app = TuiApp(ctx);
    // Encerramento limpo: restaura o terminal e fecha transport/fila.
    final sigtermSub = Platform.isWindows
        ? null
        : ProcessSignal.sigterm.watch().listen((_) {
            Term.restore();
            exit(0);
          });
    try {
      final code = await _runFullTuiInner(ctx, app, area: area);
      return code;
    } finally {
      await sigtermSub?.cancel();
      await ctx.close();
    }
  } on SqliteException catch (e) {
    Term.restore();
    _writeDatabaseError(e, dbPath);
    try {
      await db?.close();
    } catch (_) {}
    return 1;
  } catch (e) {
    Term.restore();
    stderr.writeln('Erro: $e');
    try {
      await db?.close();
    } catch (_) {}
    return 1;
  }
}

/// Loop da TUI — direto numa área ou no menu completo.
Future<int> _runFullTuiInner(
  TuiContext ctx,
  TuiApp app, {
  String area = '',
}) async {
  if (area.trim().isNotEmpty) {
    final screen = TuiApp.resolveArea(ctx, area.trim());
    if (screen == null) {
      stderr.writeln(
        'Área desconhecida: "$area"\n'
        'Disponíveis: ${TuiApp.entries.map((e) => e.label.toLowerCase()).join(', ')}',
      );
      return 2;
    }
    if (!Term.isInteractive) {
      stderr.writeln(const TuiNotInteractive().toString());
      return 1;
    }
    Term.enterAlt();
    Term.enterRaw();
    // Telas diretas também rodam com o sync residente ativo.
    try {
      await ctx.sync.start();
    } catch (_) {}
    try {
      await screen.run();
    } finally {
      Term.restore();
    }
    return 0;
  }
  return app.run();
}

/// Histórico de 180 dias para o recomendador — mesma janela da GUI.
Future<List<TransactionModel>> _recentHistory(AppDatabase db) async {
  final all = await TransactionRepositoryImpl(db).watchAllTransactions().first;
  final since = DateTime.now().subtract(const Duration(days: 180));
  return all.where((t) => !t.date.isBefore(since)).toList();
}

/// `bestfin sync` — sincroniza uma vez e sai, sem TUI nem terminal.
/// Para scripts e cron. Exit codes: 0 ok, 1 sem identidade/erro, 2 uso.
Future<int> _runSyncOnce({
  String? dbOverride,
  List<String> extra = const [],
}) async {
  if (extra.isNotEmpty) {
    stderr.writeln('`bestfin sync` não aceita argumentos (use --db <path>).');
    return 2;
  }
  final dbPath = resolveBestfinDbPath(override: dbOverride);
  if (!_ensureDbFile(dbPath)) return 1;

  AppDatabase? db;
  try {
    db = _openDb(dbPath);
    final transport = NostrSyncService(db);
    final identity = await transport.loadIdentity();
    if (identity == null) {
      stderr.writeln(
        'Nenhuma identidade de sincronização configurada. '
        'Configure pelo app gráfico (Sincronização → Identidade).',
      );
      await transport.dispose();
      await db.close();
      return 1;
    }
    final service = SyncService(db, transport);
    final result = await service.syncNow();
    await transport.dispose();
    if (result.success) {
      stdout.writeln(
        'sync ok — enviados ${result.pushed}, recebidos ${result.pulled}, '
        'falhas ${result.failed}'
        '${result.deferred > 0 ? ', adiados ${result.deferred} (atualize o app)' : ''}',
      );
      await db.close();
      return 0;
    }
    stderr.writeln(result.errorMessage ?? 'Falha ao sincronizar.');
    await db.close();
    return 1;
  } on SqliteException catch (e) {
    _writeDatabaseError(e, dbPath);
    try {
      await db?.close();
    } catch (_) {}
    return 1;
  } catch (e) {
    stderr.writeln('Erro: $e');
    try {
      await db?.close();
    } catch (_) {}
    return 1;
  }
}

/// `bestfin syncd` — daemon headless de sincronização para systemd/módulo
/// NixOS (task 61). Identidade via `--key-file <path>` (`nsec1…`,
/// `BESTFIN:1:<hex>` ou mnemônico), em texto plano ou cifrado com SOPS — a
/// descriptografia é feita pelo próprio daemon via `sops -d`. Exit codes:
/// 0 ok, 1 erro, 2 uso.
Future<int> _runSyncDaemon({
  String? dbOverride,
  String? keyFile,
  List<String> extra = const [],
}) async {
  // `bestfin syncd accept` (task 90): grava a identidade no key-file.
  if (extra.isNotEmpty && extra.first == 'accept') {
    var force = false;
    var fromApp = false;
    final rest = <String>[];
    for (final a in extra.skip(1)) {
      if (a == '--force') {
        force = true;
      } else if (a == '--from-app') {
        fromApp = true;
      } else {
        rest.add(a);
      }
    }
    if (rest.length > (fromApp ? 0 : 1)) {
      stderr.writeln('syncd accept: argumentos demais: ${rest.join(' ')}');
      return 2;
    }
    return runSyncdAccept(
      keyFile: keyFile,
      key: rest.isEmpty ? null : rest.first,
      force: force,
      loadAppPayload: fromApp ? () => _loadAppPairingPayload(dbOverride) : null,
    );
  }

  // `--key-file` já foi consumido pelo parser global (que também atende a
  // TUI); ainda aceitamos a forma posicional em [extra] para chamadas
  // antigas/compatibilidade.
  final unknown = <String>[];
  for (var i = 0; i < extra.length; i++) {
    if (extra[i] == '--key-file' && i + 1 < extra.length) {
      keyFile ??= extra[i + 1];
      i++;
    } else if (extra[i].startsWith('--key-file=')) {
      keyFile ??= extra[i].substring('--key-file='.length);
    } else {
      unknown.add(extra[i]);
    }
  }
  if (unknown.isNotEmpty) {
    stderr.writeln('syncd: argumentos desconhecidos: ${unknown.join(' ')}');
    return 2;
  }

  final dbPath = resolveBestfinDbPath(override: dbOverride);
  if (!_ensureDbFile(dbPath)) return 1;
  return runSyncDaemon(db: _openDb(dbPath), keyFile: keyFile);
}

/// `bestfin pair` — QR/código de pareamento (task 90). A identidade vem do
/// key-file indicado, do `syncd` desta máquina ou do app Linux/TUI.
Future<int> _runPair({
  String? dbOverride,
  String? keyFile,
  List<String> extra = const [],
}) async {
  var from = PairSource.auto;
  var showCode = false;
  for (var i = 0; i < extra.length; i++) {
    final a = extra[i];
    if (a == '--code') {
      showCode = true;
    } else if (a == '--from' && i + 1 < extra.length) {
      final v = extra[++i];
      final match = PairSource.values.where(
        (s) => s != PairSource.auto && s.name == v,
      );
      if (match.isEmpty) {
        stderr.writeln('pair: --from aceita syncd ou app.');
        return 2;
      }
      from = match.first;
    } else {
      stderr.writeln('pair: argumento desconhecido: $a');
      return 2;
    }
  }
  return runPair(
    keyFile: keyFile,
    from: from,
    showCode: showCode,
    loadAppPayload: () => _loadAppPairingPayload(dbOverride),
  );
}

/// Payload de pareamento da identidade do app Linux/TUI (armazenamento
/// seguro), ou null se não houver identidade/banco.
Future<String?> _loadAppPairingPayload(String? dbOverride) async {
  final dbPath = resolveBestfinDbPath(override: dbOverride);
  if (!File(dbPath).existsSync()) return null;
  final db = _openDb(dbPath);
  final transport = NostrSyncService(db);
  try {
    final identity = await transport.loadIdentity();
    return identity == null ? null : transport.pairingPayload;
  } catch (_) {
    return null;
  } finally {
    try {
      await transport.dispose();
    } catch (_) {}
    await db.close();
  }
}

/// `bestfin keygen` — gera uma identidade nova com raiz `nsec1…`.
///
/// stdout recebe o keypair em três linhas, nesta ordem: `nsec: nsec1…`,
/// `npub: npub1…` e `pubkey: <hex>`. Como `extractIdentityContent` acha o
/// token `nsec1…` em qualquer ponto do conteúdo, o arquivo inteiro
/// (`bestfin keygen > sync.key`) é aceito como key-file do `syncd`. stderr
/// recebe só o aviso de backup único — nenhum material de chave.
Future<int> runKeygen({StringSink? out, StringSink? err}) async {
  final stdoutSink = out ?? stdout;
  final stderrSink = err ?? stderr;
  final material = await generateNsecIdentity();
  stdoutSink
    ..writeln('nsec: ${material.backupSecret}')
    ..writeln('npub: ${material.npub}')
    ..writeln('pubkey: ${material.pubkeyHex}');
  stderrSink.writeln(
    'Guarde o nsec acima em local seguro: é o único backup da identidade.',
  );
  return 0;
}

/// `bestfin debug <comando>` — ferramentas de diagnóstico do domínio.
///
/// Hoje só `category-backtest`: mede o classificador de categoria no banco real
/// do usuário e imprime **apenas números agregados** (nunca descrições, nomes,
/// valores ou ids). O banco é aberto somente para leitura de dados; se o
/// arquivo não existir, o comando falha em vez de criar um banco novo. Exit
/// codes: 0 ok, 1 erro, 2 uso.
Future<int> _runDebug(List<String> args, {String? dbOverride}) async {
  if (args.isEmpty) {
    _printDebugHelp();
    return 0;
  }

  final command = args.first.toLowerCase();
  final rest = args.sublist(1);

  switch (command) {
    case 'ocr-dump':
      return runOcrDump(rest);
    case 'category-backtest':
      if (rest.contains('--help') || rest.contains('-h')) {
        _printCategoryBacktestHelp();
        return 0;
      }
      if (rest.isNotEmpty) {
        stderr.writeln(
          'debug category-backtest: argumentos desconhecidos: ${rest.join(' ')}',
        );
        return 2;
      }

      final dbPath = resolveBestfinDbPath(override: dbOverride);
      if (!File(dbPath).existsSync()) {
        stderr.writeln('Banco não encontrado em $dbPath');
        return 1;
      }

      AppDatabase? db;
      try {
        db = _openDb(dbPath);
        return await runCategoryBacktest(db: db);
      } on SqliteException catch (e) {
        final msg = e.message.toLowerCase();
        if (msg.contains('locked') || msg.contains('busy')) {
          stderr.writeln(
            'Banco em uso por outro processo (app gráfico aberto?).',
          );
        } else {
          stderr.writeln('Erro no banco: ${e.message}');
        }
        return 1;
      } catch (e) {
        stderr.writeln('Erro: $e');
        return 1;
      } finally {
        try {
          await db?.close();
        } catch (_) {}
      }
    default:
      stderr.writeln('Comando debug desconhecido: $command');
      _printDebugHelp();
      return 2;
  }
}

void _printDebugHelp() {
  stdout.writeln('''
bestfin debug — ferramentas de diagnóstico (não alteram o banco)

Uso:
  bestfin debug category-backtest [--db <caminho>]
  bestfin debug ocr-dump <imagem> [--out <pasta>] [--expected]

Comandos:
  category-backtest   Roda o backtest do classificador de categoria sobre o
                      histórico e imprime só números agregados (previsões,
                      acertos, % de acerto e cobertura por sinal). Nunca
                      imprime descrições, nomes, valores ou ids.
  ocr-dump            Roda o OCR (tesseract) numa imagem de comprovante e
                      exporta o RecognizedDocument em JSON — a captura do
                      corpus de testes da importação (tarefa 82). Com
                      --expected, grava também o expected.json lido pelo
                      extrator. O conteúdo é do comprovante: anonimize
                      antes de versionar.
''');
}

void _printCategoryBacktestHelp() {
  stdout.writeln('''
bestfin debug category-backtest — backtest do classificador de categoria

Uso:
  bestfin debug category-backtest [--db <caminho>]

Percorre o histórico em ordem cronológica e prevê cada transação usando apenas
as anteriores, comparando com a categoria real. Saída: apenas números — total
de transações avaliadas, previsões, acertos, cobertura e acerto por sinal
(entity, description, tokens, general).

O banco é aberto somente para leitura. Sem histórico avaliável, o comando
termina com sucesso e mostra zeros.
''');
}

void _printHelp() {
  stdout.writeln('''
BestFin — interface de terminal

Uso:
  bestfin tui [--db <caminho>]              Abre o app completo no terminal
  bestfin tui <área> [--db <caminho>]       Abre direto em uma área
  bestfin tui --key-file <path>             Usa a identidade do arquivo (nsec1…,
                                            BESTFIN:1, mnemônico ou SOPS) só nesta
                                            sessão, sem keyring/secure storage
  bestfin add "<frase>" [--db <caminho>]   Cria transação por linguagem natural
  bestfin add [--db <caminho>]              Assistente rápido de lançamento
  bestfin sync [--db <caminho>]             Sincroniza uma vez e sai (scripts)
  bestfin syncd --key-file <path>           Daemon headless de sync (systemd);
                                            arquivo de chave plano ou SOPS-criptografado
  bestfin keygen                            Gera um keypair nsec1…/npub1… para syncd
  bestfin syncd accept --key-file <path> [--force] [--from-app]
                                            Grava no key-file a chave de um dispositivo
                                            com dados (lida do stdin) ou a do app local
  bestfin pair [--code] [--from syncd|app] [--key-file <path>]
                                            QR (e código) para parear outro dispositivo;
                                            identidade do syncd desta máquina ou do app
  bestfin debug category-backtest           Backtest só-leitura do classificador
                                            de categoria (imprime só agregados)
  bestfin --help                            Mostra esta ajuda

Áreas disponíveis em "bestfin tui <área>":
${TuiApp.entries.map((e) => '  ${e.label.toLowerCase().padRight(22)}${e.hint}').join('\n')}

Exemplos:
  bestfin tui
  bestfin tui relatorios
  bestfin tui metas
  bestfin add "mercado 50 no cartão"
  bestfin add "recebi 3000 de salário na conta corrente"
  bestfin add --db /tmp/test.sqlite "teste 10"
  bestfin sync  # em cron: */5 * * * * bestfin sync

Sync residente: com `bestfin tui` aberto, o sincronismo é contínuo —
mudanças de outros dispositivos aparecem em segundos e tudo que você
grava é publicado automaticamente (sem "Sincronizar agora").

Opções:
  --db <path>   Caminho do bestfin.sqlite (padrão: ~/Documentos/bestfin.sqlite)

Navegação na TUI:
  ↑↓ / j k   navegar          ↵   abrir / confirmar
  1-9        seleção direta    q   voltar / sair
  Os atalhos de cada tela aparecem no rodapé.
''');
}

void _printAddHelp() {
  stdout.writeln('''
bestfin add — cria transação por linguagem natural

Uso:
  bestfin add "<frase em linguagem natural>" [--db <path>]
  bestfin add  (sem frase abre o assistente TUI)

A frase é analisada por um parser heurístico local (valor, tipo, conta, categoria).
Se um backend System One estiver configurado, ele refina tipo e categoria.
Caso contrário, o LLM on-device em :8087 pode refinar a extração.
Campos de baixa confiança são confirmados na TUI antes de salvar.

Exemplos:
  bestfin add "mercado 50 no cartão"
  bestfin add "recebi 2500 salário"
  bestfin add "transferência 200 da carteira para banco do brasil"
''');
}

// ── Helpers de banco ─────────────────────────────────────────────────

/// Segunda passada do `add` (task 58): consulta o recomendador estatístico
/// da GUI ([rankQuickSuggestions]/[predictCategory]) quando o parser
/// heurístico deixou conta/categoria em aberto ou de baixa confiança.
Future<ParsedTransaction> _applySuggestions(
  ParsedTransaction p,
  AppDatabase db,
) async {
  final needsCategory =
      p.type != TransactionType.transfer &&
      (p.categoryId == null ||
          p.confidences['category'] == FieldConfidence.low);
  final needsAccount =
      p.accountId == null || p.confidences['account'] == FieldConfidence.low;
  if (!needsCategory && !needsAccount) return p;

  final repo = TransactionRepositoryImpl(db);
  final history = (await repo.watchAllTransactions().first)
      .where(
        (t) =>
            t.date.isAfter(DateTime.now().subtract(const Duration(days: 180))),
      )
      .toList();

  // Regras de categorização do usuário (task 86): vencem o palpite
  // estatístico e valem mesmo sem histórico.
  final rules = needsCategory
      ? [
          for (final row in await db.categorizationRulesDao.getAllRules())
            CategorizationRuleRepositoryImpl.fromRow(row),
        ]
      : const <CategorizationRule>[];
  if (history.isEmpty && rules.isEmpty) return p;

  final now = DateTime.now();
  String? category;
  var categoryFromRule = false;
  if (needsCategory) {
    final allowed = {
      for (final c in await (db.select(
        db.categories,
      )..where((t) => t.isArchived.equals(false))).get())
        c.id,
    };
    final prediction = predictCategoryWithSource(
      history,
      type: p.type,
      description: p.description,
      now: now,
      rules: rules,
      allowedCategoryIds: allowed,
    );
    category = prediction?.categoryId;
    categoryFromRule = prediction?.source == PredictionSource.rule;
  }

  String? account = p.accountId;
  if (needsAccount &&
      p.description != null &&
      p.description!.trim().isNotEmpty) {
    final needle = p.description!.trim().toLowerCase();
    for (final s in rankQuickSuggestions(
      history,
      now: now,
      typeFilter: p.type,
    )) {
      if (s.description.trim().toLowerCase() == needle) {
        account ??= s.accountId;
        category ??= s.categoryId;
        break;
      }
    }
  }

  if (category == null && account == p.accountId) return p;

  final confidences = Map<String, FieldConfidence>.of(p.confidences);
  if (categoryFromRule) {
    // Regra é determinística, definida pelo próprio usuário.
    confidences['category'] = FieldConfidence.high;
  } else if (category != null &&
      confidences['category'] != FieldConfidence.high) {
    confidences['category'] = FieldConfidence.medium;
  }
  if (account != null && account != p.accountId) {
    confidences['account'] = FieldConfidence.medium;
  }

  return ParsedTransaction(
    type: p.type,
    amountCents: p.amountCents,
    accountId: account ?? p.accountId,
    toAccountId: p.toAccountId,
    categoryId: category ?? p.categoryId,
    description: p.description,
    confidences: confidences,
    rawPhrase: p.rawPhrase,
  );
}

void _writeDatabaseError(SqliteException error, String dbPath) {
  final message = error.message.toLowerCase();
  if (message.contains('locked') || message.contains('busy')) {
    stderr.writeln(
      'Banco está em uso por outro processo (app gráfico aberto?).\n'
      'Feche o app e tente novamente.',
    );
    return;
  }
  if (message.contains('file is not a database')) {
    stderr.writeln(
      'O arquivo não é um banco SQLite válido: $dbPath\n'
      'Ele pode estar corrompido ou incompleto. O BestFin não o alterou.\n'
      'Preserve ou renomeie o arquivo e restaure um backup pelo app gráfico '
      '(Restaurar de um backup), ou informe outro banco com --db <path>.',
    );
    return;
  }
  stderr.writeln('Erro no banco: ${error.message}');
}

AppDatabase _openDb(String dbPath) {
  final file = File(dbPath);
  // Garante diretório existe
  final dir = Directory(p.dirname(dbPath));
  if (!dir.existsSync()) dir.createSync(recursive: true);

  // Arquivo truncado/lixo (restauração interrompida, cópia parcial) só é
  // detectado pelo SQLite no primeiro acesso à página 1 — o
  // `PRAGMA journal_mode = WAL` abaixo — e vira
  // `SqliteException(26): file is not a database`. Põe de lado e segue com um
  // banco novo em vez de derrubar a TUI/CLI.
  if (inspectSqliteFile(file) == SqliteFileState.notADatabase) {
    final moved = quarantineInvalidDatabase(dbPath);
    stderr.writeln(
      'Banco inválido em $dbPath (não é um arquivo SQLite).\n'
      '${moved == null ? 'Não foi possível movê-lo de lado.' : 'Movido para: ${moved.path}'}\n'
      'Um banco novo será criado.',
    );
  }

  // No Linux, banco é em texto claro — não usa DbEncryption.
  // Usa busy_timeout para não travar se a GUI estiver aberta.
  final executor = NativeDatabase.createInBackground(
    file,
    setup: (db) {
      db.execute('PRAGMA journal_mode = WAL;');
      db.execute('PRAGMA busy_timeout = 2000;');
    },
  );
  return AppDatabase.forTesting(executor);
}

Future<(List<Account>, List<Category>)> _loadAccountsAndCategories(
  AppDatabase db,
) async {
  final accounts = await (db.select(
    db.accounts,
  )..where((t) => t.isArchived.equals(false))).get();
  final categories = await (db.select(
    db.categories,
  )..where((t) => t.isArchived.equals(false))).get();
  return (accounts, categories);
}

// ── Fluxos ───────────────────────────────────────────────────────────

Future<int> _runAddPhrase(String phrase, {String? dbOverride}) async {
  final dbPath = resolveBestfinDbPath(override: dbOverride);
  if (!_ensureDbFile(dbPath)) return 1;

  AppDatabase? db;
  try {
    db = _openDb(dbPath);
    final (accounts, categories) = await _loadAccountsAndCategories(db);

    if (accounts.isEmpty) {
      stderr.writeln(
        'Nenhuma conta cadastrada. Crie uma conta no app gráfico primeiro.',
      );
      await db.close();
      return 1;
    }

    // Parser heurístico
    final parser = NlParser(accounts: accounts, categories: categories);
    var parsed = parser.parse(phrase);

    // Refinamento opcional via contrato System One. Jev é o padrão quando
    // TYPESAFE_API_KEY existe; URL/model customizados aceitam Laya, Von ou
    // outro backend compatível. Nenhum segredo é persistido ou logado.
    final systemOneConfig = SystemOneConfig.fromEnvironment();
    if (systemOneConfig != null) {
      final client = systemOneConfig.createClient();
      try {
        final refined = await SystemOneTransactionRefiner(
          client: client,
          model: systemOneConfig.model,
        ).refine(parsed, phrase, categories: categories);
        if (refined != null) parsed = refined;
      } finally {
        client.close();
      }
    } else {
      // Fallback local legado: só consulta llama-server se já estiver pronto.
      final llm = LlmBridge();
      final refined = await llm.refine(
        parsed,
        phrase,
        accountNames: accounts.map((a) => a.name).toList(),
        categoryNames: categories.map((c) => c.name).toList(),
      );
      if (refined != null) parsed = refined;
    }

    // Segunda passada: recomendador estatístico (task 58) quando o parser
    // deixou conta/categoria nulas ou de baixa confiança.
    parsed = await _applySuggestions(parsed, db);

    // Validação mínima antes da TUI
    if (parsed.amountCents == null || parsed.amountCents! <= 0) {
      stderr.writeln('Não foi possível extrair o valor da frase: "$phrase"');
      stderr.writeln(
        'Tente incluir o valor (ex: "mercado 50"). Abrindo assistente...',
      );
      final wizardResult = await _runTuiWizardWithParsed(
        parsed,
        db,
        accounts,
        categories,
      );
      await db.close();
      return wizardResult;
    }

    // Sempre confirma na TUI antes de salvar (requisito da task)
    final tui = TuiRunner(
      accounts: accounts,
      categories: categories,
      historyLoader: () => _recentHistory(db!),
    );

    // Se todos os campos são high confidence, ainda mostra confirmação mas pode salvar direto
    final needsEdit =
        parsed.lowConfidenceFields.isNotEmpty ||
        parsed.accountId == null ||
        (parsed.type == TransactionType.transfer && parsed.toAccountId == null);

    ParsedTransaction? finalParsed;
    if (!needsEdit && Term.isInteractive) {
      finalParsed = await tui.confirmParsed(parsed);
    } else if (!needsEdit && !Term.isInteractive) {
      // Sem terminal (pipe/script): salva direto se completo, senão erro
      if (parsed.isComplete) {
        finalParsed = parsed;
      } else {
        stderr.writeln(
          'Campos incompletos e sem terminal para confirmação: ${parsed.lowConfidenceFields}',
        );
        await db.close();
        return 1;
      }
    } else {
      // Tem campos de baixa confiança — confirma
      if (Term.isInteractive) {
        finalParsed = await tui.confirmParsed(parsed);
      } else {
        stderr.writeln(
          'Campos de baixa confiança (${parsed.lowConfidenceFields}) exigem confirmação em terminal interativo.',
        );
        await db.close();
        return 1;
      }
    }

    if (finalParsed == null) {
      stdout.writeln('Cancelado.');
      await db.close();
      return 130;
    }

    // Valida final
    if (finalParsed.amountCents == null || finalParsed.amountCents! <= 0) {
      stderr.writeln('Valor inválido.');
      await db.close();
      return 1;
    }
    if (finalParsed.accountId == null) {
      stderr.writeln('Conta é obrigatória.');
      await db.close();
      return 1;
    }
    if (finalParsed.type == TransactionType.transfer &&
        finalParsed.toAccountId == null) {
      stderr.writeln('Transferência requer conta de destino.');
      await db.close();
      return 1;
    }

    final repo = TransactionRepositoryImpl(db);
    final id = await _createWithBusyHandling(
      repo,
      finalParsed,
      tui: Term.isInteractive ? tui : null,
    );

    if (id == null) {
      await db.close();
      return 1;
    }

    if (Term.isInteractive) {
      tui.showSuccess(id, finalParsed);
    } else {
      stdout.writeln('Transação criada: $id');
    }
    await db.close();
    return 0;
  } on SqliteException catch (e) {
    _writeDatabaseError(e, dbPath);
    try {
      await db?.close();
    } catch (_) {}
    return 1;
  } catch (e) {
    stderr.writeln('Erro: $e');
    try {
      await db?.close();
    } catch (_) {}
    return 1;
  }
}

Future<int> _runTuiWizard({String? dbOverride}) async {
  final dbPath = resolveBestfinDbPath(override: dbOverride);
  if (!_ensureDbFile(dbPath)) return 1;
  AppDatabase? db;
  try {
    db = _openDb(dbPath);
    final (accounts, categories) = await _loadAccountsAndCategories(db);
    if (accounts.isEmpty) {
      stderr.writeln('Nenhuma conta cadastrada.');
      await db.close();
      return 1;
    }
    final tui = TuiRunner(
      accounts: accounts,
      categories: categories,
      historyLoader: () => _recentHistory(db!),
    );
    final parsed = await tui.runWizard();
    if (parsed == null) {
      stdout.writeln('Cancelado.');
      await db.close();
      return 130;
    }
    final repo = TransactionRepositoryImpl(db);
    final id = await _createWithBusyHandling(repo, parsed, tui: tui);
    if (id == null) {
      await db.close();
      return 1;
    }
    tui.showSuccess(id, parsed);
    await db.close();
    return 0;
  } catch (e) {
    stderr.writeln('Erro: $e');
    try {
      await db?.close();
    } catch (_) {}
    return 1;
  }
}

Future<int> _runTuiWizardWithParsed(
  ParsedTransaction parsed,
  AppDatabase db,
  List<Account> accounts,
  List<Category> categories,
) async {
  final tui = TuiRunner(
    accounts: accounts,
    categories: categories,
    historyLoader: () => _recentHistory(db),
  );
  final edited = await tui.runWizard(initial: parsed);
  if (edited == null) {
    stdout.writeln('Cancelado.');
    return 130;
  }
  final repo = TransactionRepositoryImpl(db);
  final id = await _createWithBusyHandling(repo, edited, tui: tui);
  if (id == null) return 1;
  tui.showSuccess(id, edited);
  return 0;
}

Future<String?> _createWithBusyHandling(
  TransactionRepositoryImpl repo,
  ParsedTransaction p, {
  TuiRunner? tui,
}) async {
  try {
    final id = await CreateTransaction(repo).call(
      date: DateTime.now(),
      description: p.description ?? 'Lançamento CLI',
      type: p.type.name,
      amount: p.amountCents!,
      categoryId: p.type == TransactionType.transfer ? null : p.categoryId,
      accountId: p.accountId!,
      toAccountId: p.toAccountId,
    );
    return id;
  } on SqliteException catch (e) {
    final msg = e.message.toLowerCase();
    if (msg.contains('locked') || msg.contains('busy')) {
      final err =
          'Banco em uso (app gráfico aberto?). Feche o app e tente novamente.';
      if (tui != null)
        tui.showError(err);
      else
        stderr.writeln(err);
    } else {
      final err = 'Erro ao salvar: $e';
      if (tui != null)
        tui.showError(err);
      else
        stderr.writeln(err);
    }
    return null;
  } catch (e) {
    final err = 'Erro ao salvar: $e';
    if (tui != null)
      tui.showError(err);
    else
      stderr.writeln(err);
    return null;
  }
}
