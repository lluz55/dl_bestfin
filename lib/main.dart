import 'dart:async';
import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:bestfin/core/router/app_router.dart';
import 'package:bestfin/core/shell/app_banners_overlay.dart';
import 'package:bestfin/core/shell/app_shortcuts.dart';
import 'package:bestfin/core/theme/app_theme.dart';
import 'package:bestfin/core/theme/custom_seed_provider.dart';
import 'package:bestfin/core/theme/theme_provider.dart';
import 'package:bestfin/features/gamification/presentation/widgets/badge_unlock_overlay.dart';
import 'package:bestfin/features/gamification/presentation/providers/gamification_providers.dart';
import 'package:bestfin/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:bestfin/features/onboarding/presentation/providers/tutorial_provider.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/shared_intake_provider.dart';
import 'package:bestfin/features/recurring/presentation/providers/recurring_provider.dart';
import 'package:bestfin/core/providers/privacy_provider.dart';
import 'package:bestfin/core/providers/default_account_provider.dart';
import 'package:bestfin/core/providers/user_profile_provider.dart';
import 'package:bestfin/core/providers/sidebar_provider.dart';
import 'package:bestfin/core/providers/reminders_settings_provider.dart';
import 'package:bestfin/core/database/database_provider.dart';
import 'package:bestfin/core/notifications/notification_service.dart';
import 'package:bestfin/core/notifications/financial_alerts_service.dart';
import 'package:bestfin/core/notifications/reminder_provider.dart';
import 'package:bestfin/core/notifications/reminder_scheduler.dart';
import 'package:bestfin/core/notifications/priority_reminder_provider.dart';
import 'package:bestfin/core/notifications/priority_reminder_scheduler.dart';
import 'package:bestfin/features/priorities/presentation/providers/priorities_provider.dart';
import 'package:bestfin/features/security/presentation/providers/security_provider.dart';
import 'package:bestfin/features/security/presentation/widgets/lock_overlay.dart';
import 'package:bestfin/features/sync/presentation/providers/sync_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:mcp_toolkit/mcp_toolkit.dart';
import 'package:bestfin/cli/cli_main.dart';
import 'package:bestfin/cli/sync_daemon.dart';
import 'package:bestfin/cli/syncd_identity.dart';
import 'package:bestfin/features/sync/data/services/nostr_sync_service.dart';

void main(List<String> args) async {
  // Modo CLI/TUI — intercepta antes de qualquer inicialização Flutter.
  // Quando invocado como `bestfin add ...` ou `bestfin tui`, o embedder
  // Linux passa os argumentos via FlDartProject; aqui desviamos para o
  // bootstrap mínimo (sem WidgetsFlutterBinding/runApp) e encerramos o
  // processo — a janela GTK nunca é exibida (first_frame_cb nunca dispara).
  if (args.isNotEmpty) {
    // O subcomando é o primeiro token que não é flag nem valor de `--db`
    // (aceita tanto `bestfin tui` quanto `bestfin --db /tmp/x tui`).
    const cliCommands = {
      'add',
      'tui',
      'sync',
      'syncd',
      'keygen',
      'pair',
      'help',
      '--help',
      '-h',
    };
    var isCli = false;
    for (var i = 0; i < args.length; i++) {
      final token = args[i].toLowerCase();
      if (token == '--db') {
        i++; // pula o caminho
        continue;
      }
      if (token.startsWith('--db=')) continue;
      isCli = cliCommands.contains(token);
      break;
    }
    if (isCli) {
      // runCli faz a filtragem das flags; aqui só garantimos que a árvore de
      // widgets nunca seja construída — nenhum frame, nenhuma janela GTK.
      final code = await runCli(args);
      exit(code);
    }
  }

  // GUI: `--use-syncd` usa a identidade do `syncd` que roda nesta máquina
  // (mesmo arquivo da unit), sem passar pelo keyring/secure storage.
  if (args.contains('--use-syncd')) {
    final path = await discoverSyncdKeyFile();
    if (path == null) {
      debugPrint(
        '[main] --use-syncd: key-file do syncd não encontrado ou sem '
        'permissão de leitura',
      );
    } else {
      final material = await readIdentityKeyFile(path);
      if (material == null) {
        debugPrint('[main] --use-syncd: arquivo sem identidade válida');
      } else {
        NostrSyncService.inMemoryIdentityOverride = material;
        debugPrint('[main] --use-syncd: identidade do syncd ativada');
      }
    }
  }

  WidgetsFlutterBinding.ensureInitialized();
  // Ferramentas de inspeção via MCP: só em debug — em release/profile não há
  // motivo para registrar as extensões de serviço nem pagar a inicialização.
  if (kDebugMode) {
    MCPToolkitBinding.instance
      ..initialize()
      ..initializeFlutterToolkit();
  }

  // Inter e Fira Code vão empacotadas em assets/google_fonts/ — o app nunca
  // baixa fonte em runtime (sem rede no primeiro uso, sem troca de fonte
  // depois do primeiro frame).
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    for (final file in const ['OFL-Inter.txt', 'OFL-FiraCode.txt']) {
      final license = await rootBundle.loadString('assets/google_fonts/$file');
      yield LicenseEntryWithLineBreaks(const ['google_fonts'], license);
    }
  });

  // O workaround de carregamento do sqlite3/SQLCipher em Android antigo é
  // aplicado por DbEncryption.openExecutor no momento de abrir o banco.

  // As notificações NÃO são inicializadas aqui: nada antes do primeiro frame
  // depende delas, então `ensureNotificationsInitialized` roda no pós-frame
  // (ver _BestFinAppState.initState) e o startup não espera por ela.

  // Leituras independentes do estado inicial — em paralelo, não em série.
  final (
    prefs,
    onboardingCompleted,
    onboardingStep,
    accountDraft,
    biometrics,
    pinLock,
    tutorialSeen,
  ) = await (
    SharedPreferences.getInstance(),
    OnboardingActions.readCompleted(),
    OnboardingActions.readStep(),
    OnboardingActions.readAccountDraft(),
    OnboardingActions.readBiometrics(),
    OnboardingActions.readPinLock(),
    TutorialActions.readSeen(),
  ).wait;
  initialOnboardingCompleted = onboardingCompleted;
  initialOnboardingStep = onboardingStep;
  initialOnboardingAccountDraft = accountDraft;
  initialBiometricsEnabled = biometrics;
  initialPinLockEnabled = pinLock;
  initialTutorialSeen = tutorialSeen;
  initialIsLocked = initialBiometricsEnabled || initialPinLockEnabled;
  initialAlwaysHideValues = prefs.getBool(kAlwaysHideValuesKey) ?? false;
  if (initialAlwaysHideValues) {
    initialValuesHidden = true;
  } else {
    initialValuesHidden = prefs.getBool(kValuesHiddenKey) ?? false;
  }
  initialDefaultAccountId = prefs.getString(kDefaultAccountIdKey);
  initialSidebarCollapsed = prefs.getBool(kSidebarCollapsedKey) ?? false;
  initialRemindersEnabled = prefs.getBool(kRemindersEnabledKey) ?? true;
  initialReminderLeadTimeDays =
      prefs.getInt(kReminderLeadTimeDaysKey) ?? ReminderLeadTime.oneDay.days;
  initialUserName = prefs.getString(kUserNameKey);
  initialUserPhotoPath = prefs.getString(kUserPhotoPathKey);
  await loadPriorityPreferences();
  runApp(const ProviderScope(child: BestFinApp()));
}

class BestFinApp extends ConsumerStatefulWidget {
  const BestFinApp({super.key});

  @override
  ConsumerState<BestFinApp> createState() => _BestFinAppState();
}

class _BestFinAppState extends ConsumerState<BestFinApp>
    with WidgetsBindingObserver {
  DateTime? _backgroundedAt;
  Timer? _reminderDueCheckTimer;
  StreamSubscription<String>? _notificationTapSubscription;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleEscKey);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Notificações inicializam depois do primeiro frame, em paralelo com a
      // geração de recorrências — o startup não espera por elas.
      final notificationsReady = ensureNotificationsInitialized();
      // getNotificationAppLaunchDetails não é implementado no Linux — só faz
      // sentido em plataformas onde uma notificação pode abrir o app.
      if (Platform.isAndroid || Platform.isIOS) {
        unawaited(
          notificationsReady.then((_) async {
            final details = await notificationsPlugin
                .getNotificationAppLaunchDetails();
            final response = details?.notificationResponse;
            final payload = response == null
                ? null
                : notificationResponsePayload(response);
            if (details?.didNotificationLaunchApp == true && payload != null) {
              unawaited(_handleNotificationTap(payload));
            }
          }),
        );
      }
      // Gera transações pendentes para regras de recorrência e só então
      // reconcilia os lembretes (a geração pode criar novas ocorrências
      // futuras que precisam de notificação agendada).
      await ref.read(generateRecurringProvider.future);
      // A reconciliação agenda notificações: precisa do plugin e do fuso
      // horário já inicializados.
      await notificationsReady;
      if (!mounted) return;
      unawaited(ref.read(reminderReconcileProvider.future));
      unawaited(ref.read(priorityReminderReconcileProvider.future));
      // Orçamento perto do limite / saldo projetado negativo.
      unawaited(ref.read(financialAlertsCheckProvider.future));
      unawaited(ref.read(gamificationServiceProvider).onAppStarted());
      unawaited(_startSync());
      // Arquivos recebidos por "Compartilhar para o BestFin" (Android).
      unawaited(ref.read(sharedIntakeProvider.notifier).start());
      // Atalhos do ícone do app (Android).
      registerAppShortcuts(ref);
    });

    // Checagem periódica de lembretes vencidos — mecanismo principal no
    // Linux (sem agendamento nativo no SO) e rede de segurança no Android.
    _reminderDueCheckTimer = Timer.periodic(const Duration(minutes: 1), (
      _,
    ) async {
      // Só dispara com o plugin pronto (a inicialização é pós-frame).
      await ensureNotificationsInitialized();
      if (!mounted) return;
      unawaited(
        ReminderScheduler(ref.read(databaseProvider)).fireDueReminders(),
      );
      unawaited(
        PriorityReminderScheduler(
          ref.read(databaseProvider),
        ).fireDue(),
      );
    });

    _notificationTapSubscription = notificationTapController.stream.listen(
      _handleNotificationTap,
    );
  }

  Future<void> _handleNotificationTap(String payload) async {
    // Payload de prioridade usa o prefixo `priority:` para não colidir com o
    // id de transação (payload legado, sem prefixo).
    if (payload.startsWith('priority:')) {
      final id = payload.substring('priority:'.length);
      if (id.isEmpty || !mounted) return;
      unawaited(ref.read(appRouterProvider).push('/priorities/$id'));
      return;
    }
    // Ação "Marcar como pago" do lembrete: conclui a transação sem abrir o
    // formulário (markAsPaid já cancela o lembrete e enfileira o sync).
    if (payload.startsWith(kMarkPaidPayloadPrefix)) {
      final id = payload.substring(kMarkPaidPayloadPrefix.length);
      if (id.isEmpty || !mounted) return;
      await ref.read(transactionRepositoryProvider).markAsPaid(id);
      return;
    }
    final tx = await ref
        .read(transactionRepositoryProvider)
        .getTransactionById(payload);
    if (tx == null || !mounted) return;
    unawaited(ref.read(appRouterProvider).push('/transaction/edit', extra: tx));
  }

  bool _handleEscKey(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.escape) return false;

    // Com o app bloqueado a árvore de navegação continua montada atrás da
    // tela de bloqueio — Esc não pode navegar às escondidas.
    if (ref.read(isLockedProvider) && ref.read(appLockEnabledProvider)) {
      return true;
    }

    // Popar via GoRouter (e não direto no Navigator raiz) mantém a lista de
    // rotas do go_router em sincronia — um pop cru pode abortar no meio e
    // deixar o Navigator travado (assert `!_debugLocked` no dispose).
    final router = ref.read(appRouterProvider);
    if (router.canPop()) {
      router.pop();
    } else {
      router.go('/home');
    }
    return true;
  }

  Future<void> _startSync() async {
    try {
      await ref.read(nostrSyncServiceProvider).loadIdentity();
    } catch (error) {
      debugPrint('[Sync] loadIdentity inesperado: $error');
    }
    // Always initialize the notifier regardless of loadIdentity outcome —
    // the periodic timer and debounce must start even without an identity
    // so they resume syncing once the user re-enters the backup secret
    // (nsec1… or the legacy mnemonic).
    ref.read(syncStateProvider);
    unawaited(ref.read(syncStateProvider.notifier).syncNow(background: true));
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleEscKey);
    WidgetsBinding.instance.removeObserver(this);
    _reminderDueCheckTimer?.cancel();
    _notificationTapSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _backgroundedAt = DateTime.now();
      // Relax the periodic safety-net poll while backgrounded to save
      // battery/data — the live subscription and resume-triggered sync
      // below cover freshness the rest of the time.
      ref.read(syncStateProvider.notifier).onAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      final appLockEnabled = ref.read(appLockEnabledProvider);
      if (appLockEnabled && _backgroundedAt != null) {
        final elapsed = DateTime.now().difference(_backgroundedAt!);
        if (elapsed.inSeconds > 60) {
          ref.read(isLockedProvider.notifier).lock();
        }
      }
      _backgroundedAt = null;
      ref.read(syncStateProvider.notifier).onAppResumed();
      // Background sync on every resume — picks up remote changes immediately.
      unawaited(ref.read(syncStateProvider.notifier).syncNow(background: true));
      ref.invalidate(financialAlertsCheckProvider);
      unawaited(ref.read(financialAlertsCheckProvider.future));
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeState = ref.watch(themeProvider);
    final customSeed = ref.watch(customSeedProvider);
    final router = ref.watch(appRouterProvider);

    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final ColorScheme lightScheme;
        final ColorScheme darkScheme;

        if (themeState.useDynamicColor &&
            lightDynamic != null &&
            darkDynamic != null) {
          lightScheme = lightDynamic.harmonized();
          darkScheme = darkDynamic.harmonized();
        } else {
          lightScheme = ColorScheme.fromSeed(
            seedColor: customSeed.effectiveSeed,
            brightness: Brightness.light,
          );
          darkScheme = ColorScheme.fromSeed(
            seedColor: customSeed.effectiveSeed,
            brightness: Brightness.dark,
          );
        }

        return MaterialApp.router(
          title: 'BestFin',
          theme: AppTheme.build(lightScheme),
          darkTheme: AppTheme.build(darkScheme),
          themeMode: themeState.mode,
          debugShowCheckedModeBanner: false,
          routerConfig: router,
          // Os banners (sync/atualização) têm estado próprio em
          // AppBannersOverlay: mostrá-los ou ocultá-los não reconstrói este
          // MaterialApp.router.
          builder: (context, child) {
            final mediaQuery = MediaQuery.of(context);
            final textScaler = effectiveTextScaler(
              system: mediaQuery.textScaler,
              userScale: themeState.textScale.factor,
            );
            return MediaQuery(
              data: mediaQuery.copyWith(textScaler: textScaler),
              child: BadgeUnlockOverlay(
                child: LockOverlay(
                  child: AppBannersOverlay(child: child ?? const SizedBox()),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
