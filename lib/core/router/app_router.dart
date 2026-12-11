import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:bestfin/features/financing/presentation/screens/debt_payoff_screen.dart';
import 'package:bestfin/core/constants/transaction_types.dart';
import 'package:bestfin/core/shell/app_shell.dart';
import 'package:bestfin/core/shell/detail_shell.dart';
import 'package:bestfin/core/theme/breakpoints.dart';
import 'package:bestfin/features/accounts/presentation/screens/account_form_screen.dart';
import 'package:bestfin/features/accounts/domain/models/account.dart';
import 'package:bestfin/features/accounts/presentation/screens/accounts_list_screen.dart';
import 'package:bestfin/features/accounts/presentation/screens/account_detail_screen.dart';
import 'package:bestfin/features/accounts/presentation/screens/reconciliation_screen.dart';
import 'package:bestfin/features/dashboard/dashboard_screen.dart';
import 'package:bestfin/features/gamification/presentation/screens/gamification_hub_screen.dart';
import 'package:bestfin/features/more/presentation/screens/more_screen.dart';
import 'package:bestfin/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:bestfin/features/onboarding/presentation/screens/onboarding_screen.dart';
import 'package:bestfin/features/installments/presentation/screens/installments_list_screen.dart';
import 'package:bestfin/features/settings/presentation/screens/settings_screen.dart';
import 'package:bestfin/features/transactions/presentation/screens/bulk_transaction_screen.dart';
import 'package:bestfin/features/transactions/presentation/screens/transaction_edit_loader_screen.dart';
import 'package:bestfin/features/transactions/presentation/screens/transaction_form_screen.dart';
import 'package:bestfin/features/transactions/presentation/screens/transaction_group_screen.dart';
import 'package:bestfin/features/transactions/domain/models/transaction.dart';
import 'package:bestfin/features/transactions/presentation/screens/transactions_list_screen.dart';
import 'package:bestfin/features/recurring/presentation/screens/recurring_list_screen.dart';
import 'package:bestfin/features/recurring/presentation/screens/subscriptions_hub_screen.dart';
import 'package:bestfin/features/goals/domain/models/goal.dart';
import 'package:bestfin/features/goals/presentation/screens/goals_list_screen.dart';
import 'package:bestfin/features/goals/presentation/screens/goal_form_screen.dart';
import 'package:bestfin/features/goals/presentation/screens/goal_detail_screen.dart';
import 'package:bestfin/features/backup/presentation/screens/backup_screen.dart';
import 'package:bestfin/features/reports/presentation/screens/reports_hub_screen.dart';
import 'package:bestfin/features/investments/presentation/screens/portfolio_screen.dart';
import 'package:bestfin/features/investments/presentation/screens/investment_form_screen.dart';
import 'package:bestfin/features/investments/presentation/screens/investment_detail_screen.dart';
import 'package:bestfin/features/financing/presentation/screens/financing_list_screen.dart';
import 'package:bestfin/features/financing/presentation/screens/financing_form_screen.dart';
import 'package:bestfin/features/financing/presentation/screens/financing_detail_screen.dart';
import 'package:bestfin/features/transactions/presentation/screens/review_queue_screen.dart';
import 'package:bestfin/features/sync/presentation/screens/login_screen.dart';
import 'package:bestfin/features/sync/presentation/screens/register_screen.dart';
import 'package:bestfin/features/sync/presentation/screens/sync_settings_screen.dart';
import 'package:bestfin/features/sync/presentation/screens/household_screen.dart';
import 'package:bestfin/features/sync/presentation/screens/mnemonic_recovery_screen.dart';
import 'package:bestfin/features/sync/presentation/screens/mnemonic_display_screen.dart';
import 'package:bestfin/features/sync/presentation/screens/identity_qr_screen.dart';
import 'package:bestfin/features/sync/presentation/screens/qr_scanner_screen.dart';
import 'package:bestfin/features/categories/domain/models/category.dart';
import 'package:bestfin/features/categories/presentation/screens/categories_screen.dart';
import 'package:bestfin/features/categories/presentation/screens/category_form_screen.dart';
import 'package:bestfin/features/investments/domain/models/investment.dart';
import 'package:bestfin/features/credit_cards/presentation/screens/credit_cards_list_screen.dart';
import 'package:bestfin/features/credit_cards/presentation/screens/credit_card_form_screen.dart';
import 'package:bestfin/features/credit_cards/presentation/screens/credit_card_detail_screen.dart';
import 'package:bestfin/features/credit_cards/presentation/screens/invoice_detail_screen.dart';
import 'package:bestfin/features/credit_cards/domain/models/credit_card.dart';
import 'package:bestfin/features/security/presentation/screens/pin_setup_screen.dart';
import 'package:bestfin/features/pdf_import/domain/models/pdf_parsed_transaction.dart';
import 'package:bestfin/features/pdf_import/domain/models/shared_file.dart';
import 'package:bestfin/features/pdf_import/presentation/screens/pdf_import_screen.dart';
import 'package:bestfin/features/pdf_import/presentation/screens/pdf_review_screen.dart';
import 'package:bestfin/features/budgets/presentation/screens/budgets_list_screen.dart';
import 'package:bestfin/features/cashflow/presentation/screens/cashflow_screen.dart';
import 'package:bestfin/features/cashflow/presentation/screens/financial_calendar_screen.dart';
import 'package:bestfin/features/bank_import/presentation/screens/bank_import_review_screen.dart';
import 'package:bestfin/features/bank_import/presentation/screens/bank_import_screen.dart';
import 'package:bestfin/features/categorization_rules/presentation/screens/categorization_rules_screen.dart';
import 'package:bestfin/features/search/presentation/screens/global_search_screen.dart';
import 'package:bestfin/features/priorities/domain/models/purchase_priority.dart';
import 'package:bestfin/features/priorities/presentation/screens/priorities_list_screen.dart';
import 'package:bestfin/features/priorities/presentation/screens/priority_detail_screen.dart';
import 'package:bestfin/features/priorities/presentation/screens/priority_form_screen.dart';

// Returns a page with no enter/exit transition on medium+ screens (tablet /
// desktop) and the default platform transition on compact screens (mobile).
// Eliminates the slide-in animation that feels heavy on wide layouts where
// pages appear side-by-side inside the DetailShell rather than full-screen.
Page<dynamic> _page(BuildContext context, Widget child) {
  if (Breakpoints.isCompact(context)) return MaterialPage(child: child);
  return NoTransitionPage(child: child);
}

/// Guarda para rotas que recebem o objeto a exibir via `state.extra`.
///
/// O `extra` não sobrevive a link direto, restauração de navegação nem a uma
/// chamada sem o argumento; nesses casos (nulo ou de tipo inesperado) a rota
/// redireciona para [fallback] — normalmente a lista correspondente — em vez
/// de quebrar com erro de cast no `pageBuilder`.
GoRouterRedirect _requireExtra<T>(String fallback) {
  return (context, state) => extraRedirect<T>(state.extra, fallback);
}

/// Decisão de [_requireExtra]: `null` (segue para a rota) quando [extra] é um
/// [T]; senão, a rota de [fallback].
@visibleForTesting
String? extraRedirect<T>(Object? extra, String fallback) =>
    extra is T ? null : fallback;

class _RouterNotifier extends ChangeNotifier {
  bool _onboardingCompleted;

  _RouterNotifier(this._onboardingCompleted);

  void update(bool value) {
    _onboardingCompleted = value;
    notifyListeners();
  }

  bool get onboardingCompleted => _onboardingCompleted;
}

final _routerNotifierProvider = Provider<_RouterNotifier>((ref) {
  final isCompleted = ref.read(onboardingCompletedProvider);
  final notifier = _RouterNotifier(isCompleted);

  ref.listen<bool>(
    onboardingCompletedProvider,
    (_, next) => notifier.update(next),
  );
  ref.onDispose(notifier.dispose);

  return notifier;
});

final appRouterProvider = Provider<GoRouter>((ref) {
  final notifier = ref.watch(_routerNotifierProvider);

  final router = GoRouter(
    initialLocation: '/home',
    refreshListenable: notifier,
    redirect: (BuildContext context, GoRouterState state) {
      final isOnboarding = state.matchedLocation.startsWith('/onboarding');
      final isSyncAuth =
          state.matchedLocation.startsWith('/sync/login') ||
          state.matchedLocation.startsWith('/sync/scan') ||
          state.matchedLocation.startsWith('/sync/recover') ||
          state.matchedLocation.startsWith('/sync/register');
      // Rotas que os próprios steps do onboarding abrem por push — sem esta
      // exceção o guard as rebate para /onboarding e o usuário volta ao
      // início do wizard ao tentar configurar PIN ou criar categoria.
      final isOnboardingSubflow =
          state.matchedLocation.startsWith('/security/pin-setup') ||
          state.matchedLocation.startsWith('/categories/new');
      if (!notifier.onboardingCompleted) {
        return (isOnboarding || isSyncAuth || isOnboardingSubflow)
            ? null
            : '/onboarding';
      }
      return isOnboarding ? '/home' : null;
    },
    routes: [
      GoRoute(
        path: '/onboarding',
        pageBuilder: (context, state) => _page(context, const OnboardingScreen()),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/transactions',
                builder: (context, state) => const TransactionsListScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/reports',
                builder: (context, state) => const ReportsHubScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/more',
                builder: (context, state) => const MoreScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/transaction/new',
        pageBuilder: (context, state) {
          final typeStr = state.uri.queryParameters['type'];
          final isCloning = state.uri.queryParameters['isCloning'] == 'true';
          final type = typeStr != null
              ? TransactionType.fromString(typeStr)
              : TransactionType.expense;
          final extra = state.extra;
          final prefilled = extra is TransactionModel ? extra : null;
          return _page(
            context,
            TransactionFormScreen(
              initialType: type,
              transaction: prefilled,
              isCloning: isCloning,
            ),
          );
        },
      ),
      GoRoute(
        path: '/transaction/bulk-new',
        pageBuilder: (context, state) {
          final typeStr = state.uri.queryParameters['type'];
          return _page(
            context,
            BulkTransactionScreen(
              initialType: typeStr != null
                  ? TransactionType.fromString(typeStr)
                  : TransactionType.expense,
            ),
          );
        },
      ),
      GoRoute(
        path: '/transaction/edit',
        // Aceita a transação em `extra` (chamadas internas) ou só o id em
        // `/transaction/edit?id=...` (link direto, notificação, restauração),
        // caso em que ela é carregada pelo repositório. Sem nenhum dos dois,
        // volta para a lista.
        redirect: (context, state) {
          if (state.extra is TransactionModel) return null;
          final id = state.uri.queryParameters['id'];
          return (id != null && id.isNotEmpty) ? null : '/transactions';
        },
        pageBuilder: (context, state) {
          final extra = state.extra;
          if (extra is TransactionModel) {
            return _page(context, TransactionFormScreen(transaction: extra));
          }
          return _page(
            context,
            TransactionEditLoaderScreen(
              transactionId: state.uri.queryParameters['id'] ?? '',
            ),
          );
        },
      ),
      GoRoute(
        path: '/transaction/group/:groupId',
        pageBuilder: (context, state) {
          final groupId = state.pathParameters['groupId']!;
          return _page(context, TransactionGroupScreen(groupId: groupId));
        },
      ),
      // ── Páginas de feature (hub "Mais") ──────────────────────────────────
      // Em telas largas renderizam ao lado da barra lateral persistente (só na
      // área de conteúdo); em mobile, tela cheia com botão de voltar. As rotas
      // e chamadas `push('/...')` existentes seguem inalteradas.
      ShellRoute(
        builder: (context, state, child) => DetailShell(child: child),
        routes: [
          GoRoute(
            path: '/accounts',
            pageBuilder: (context, state) =>
                _page(context, const AccountsListScreen()),
          ),
          GoRoute(
            path: '/accounts/new',
            pageBuilder: (context, state) =>
                _page(context, const AccountFormScreen()),
          ),
          GoRoute(
            path: '/accounts/edit',
            redirect: _requireExtra<Account>('/accounts'),
            pageBuilder: (context, state) {
              final account = state.extra as Account;
              return _page(context, AccountFormScreen(accountToEdit: account));
            },
          ),
          GoRoute(
            path: '/accounts/:id',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id']!;
              return _page(context, AccountDetailScreen(accountId: id));
            },
          ),
          GoRoute(
            path: '/accounts/:id/reconcile',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id']!;
              return _page(context, ReconciliationScreen(accountId: id));
            },
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) =>
                _page(context, const SettingsScreen()),
          ),
          GoRoute(
            path: '/priorities',
            pageBuilder: (context, state) =>
                _page(context, const PrioritiesListScreen()),
          ),
          GoRoute(
            path: '/priorities/new',
            pageBuilder: (context, state) =>
                _page(context, const PriorityFormScreen()),
          ),
          GoRoute(
            path: '/priorities/edit',
            pageBuilder: (context, state) {
              final priority = state.extra as PriorityModel;
              return _page(
                context,
                PriorityFormScreen(existingPriority: priority),
              );
            },
          ),
          GoRoute(
            path: '/priorities/:id',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id']!;
              return _page(context, PriorityDetailScreen(priorityId: id));
            },
          ),
          GoRoute(
            path: '/budgets',
            pageBuilder: (context, state) =>
                _page(context, const BudgetsListScreen()),
          ),
          GoRoute(
            path: '/cashflow',
            pageBuilder: (context, state) =>
                _page(context, const CashFlowScreen()),
          ),
          GoRoute(
            path: '/calendar',
            pageBuilder: (context, state) =>
                _page(context, const FinancialCalendarScreen()),
          ),
          GoRoute(
            path: '/backup',
            pageBuilder: (context, state) =>
                _page(context, const BackupScreen()),
          ),
          GoRoute(
            path: '/installments',
            pageBuilder: (context, state) =>
                _page(context, const InstallmentsListScreen()),
          ),
          GoRoute(
            path: '/recurring',
            pageBuilder: (context, state) =>
                _page(context, const RecurringListScreen()),
          ),
          GoRoute(
            path: '/recurring/subscriptions',
            pageBuilder: (context, state) =>
                _page(context, const SubscriptionsHubScreen()),
          ),
          GoRoute(
            path: '/goals',
            pageBuilder: (context, state) =>
                _page(context, const GoalsListScreen()),
          ),
          GoRoute(
            path: '/goals/new',
            pageBuilder: (context, state) =>
                _page(context, const GoalFormScreen()),
          ),
          GoRoute(
            path: '/goals/edit',
            redirect: _requireExtra<GoalModel>('/goals'),
            pageBuilder: (context, state) {
              final goal = state.extra as GoalModel;
              return _page(context, GoalFormScreen(existingGoal: goal));
            },
          ),
          GoRoute(
            path: '/goals/:id',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id']!;
              return _page(context, GoalDetailScreen(goalId: id));
            },
          ),
          GoRoute(
            path: '/investments',
            pageBuilder: (context, state) =>
                _page(context, const PortfolioScreen()),
          ),
          GoRoute(
            path: '/investments/new',
            pageBuilder: (context, state) =>
                _page(context, const InvestmentFormScreen()),
          ),
          GoRoute(
            path: '/investments/edit',
            redirect: _requireExtra<Investment>('/investments'),
            pageBuilder: (context, state) {
              final inv = state.extra as Investment;
              return _page(
                  context, InvestmentFormScreen(existingInvestment: inv));
            },
          ),
          GoRoute(
            path: '/investments/:id',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id']!;
              return _page(context, InvestmentDetailScreen(investmentId: id));
            },
          ),
          GoRoute(
            path: '/financing',
            pageBuilder: (context, state) =>
                _page(context, const FinancingListScreen()),
          ),
          GoRoute(
            path: '/financing/new',
            pageBuilder: (context, state) =>
                _page(context, const FinancingFormScreen()),
          ),
          GoRoute(
            path: '/financing/payoff',
            pageBuilder: (context, state) =>
                _page(context, const DebtPayoffScreen()),
          ),
          GoRoute(
            path: '/financing/:id',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id']!;
              return _page(context, FinancingDetailScreen(financingId: id));
            },
          ),
          GoRoute(
            path: '/transactions/pending',
            pageBuilder: (context, state) =>
                _page(context, const ReviewQueueScreen()),
          ),
          GoRoute(
            path: '/sync',
            pageBuilder: (context, state) =>
                _page(context, const SyncSettingsScreen()),
          ),
          GoRoute(
            path: '/sync/household',
            pageBuilder: (context, state) =>
                _page(context, const HouseholdScreen()),
          ),
          GoRoute(
            path: '/gamification',
            pageBuilder: (context, state) =>
                _page(context, const GamificationHubScreen()),
          ),
          GoRoute(
            path: '/categories',
            pageBuilder: (context, state) =>
                _page(context, const CategoriesScreen()),
          ),
          GoRoute(
            path: '/categories/edit',
            redirect: _requireExtra<CategoryModel>('/categories'),
            pageBuilder: (context, state) {
              final cat = state.extra as CategoryModel;
              return _page(context, CategoryFormScreen(categoryToEdit: cat));
            },
          ),
          GoRoute(
            path: '/credit-cards',
            pageBuilder: (context, state) =>
                _page(context, const CreditCardsListScreen()),
          ),
          GoRoute(
            path: '/credit-cards/new',
            pageBuilder: (context, state) =>
                _page(context, const CreditCardFormScreen()),
          ),
          GoRoute(
            path: '/credit-cards/edit',
            redirect: _requireExtra<CreditCardModel>('/credit-cards'),
            pageBuilder: (context, state) {
              final card = state.extra as CreditCardModel;
              return _page(context, CreditCardFormScreen(card: card));
            },
          ),
          GoRoute(
            path: '/credit-cards/:id',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id']!;
              return _page(context, CreditCardDetailScreen(cardId: id));
            },
          ),
          GoRoute(
            path: '/credit-cards/:cardId/invoices/:invoiceId',
            pageBuilder: (context, state) {
              final cardId = state.pathParameters['cardId']!;
              final invoiceId = state.pathParameters['invoiceId']!;
              return _page(
                context,
                InvoiceDetailScreen(cardId: cardId, invoiceId: invoiceId),
              );
            },
          ),
          GoRoute(
            path: '/pdf-import',
            pageBuilder: (context, state) {
              final request = state.extra is SharedImportRequest
                  ? state.extra as SharedImportRequest
                  : null;
              return _page(context, PdfImportScreen(sharedRequest: request));
            },
          ),
          GoRoute(
            path: '/pdf-import/review',
            redirect: _requireExtra<List<PdfParsedTransaction>>('/pdf-import'),
            pageBuilder: (context, state) {
              final transactions = state.extra as List<PdfParsedTransaction>;
              return _page(
                  context, PdfReviewScreen(transactions: transactions));
            },
          ),
          // ── Busca global, regras de categorização e importação OFX/CSV
          // (tasks 85, 86 e 87) ──────────────────────────────────────────
          GoRoute(
            path: '/search',
            pageBuilder: (context, state) =>
                _page(context, const GlobalSearchScreen()),
          ),
          GoRoute(
            path: '/categorization-rules',
            pageBuilder: (context, state) =>
                _page(context, const CategorizationRulesScreen()),
          ),
          GoRoute(
            path: '/bank-import',
            pageBuilder: (context, state) =>
                _page(
                  context,
                  BankImportScreen(sharedFile: state.extra as SharedFile?),
                ),
          ),
          GoRoute(
            path: '/bank-import/review',
            pageBuilder: (context, state) =>
                _page(context, const BankImportReviewScreen()),
          ),
        ],
      ),
      // ── Rotas de tela cheia (sem barra lateral) ──────────────────────────
      // Fluxos de autenticação do sync, configuração de PIN e criação de
      // categoria (subfluxo do onboarding) permanecem cobrindo a tela inteira.
      GoRoute(
        path: '/sync/login',
        pageBuilder: (context, state) => _page(context, const LoginScreen()),
      ),
      GoRoute(
        path: '/sync/register',
        pageBuilder: (context, state) =>
            _page(context, const RegisterScreen()),
      ),
      GoRoute(
        path: '/sync/recover',
        pageBuilder: (context, state) =>
            _page(context, const MnemonicRecoveryScreen()),
      ),
      GoRoute(
        path: '/sync/mnemonic-display',
        redirect: _requireExtra<String>('/sync'),
        pageBuilder: (context, state) => _page(
          context,
          MnemonicDisplayScreen(backupSecret: state.extra as String),
        ),
      ),
      GoRoute(
        path: '/sync/qr',
        redirect: _requireExtra<String>('/sync'),
        pageBuilder: (context, state) => _page(
          context,
          IdentityQrScreen(pairingPayload: state.extra as String),
        ),
      ),
      GoRoute(
        path: '/sync/scan',
        pageBuilder: (context, state) =>
            _page(context, const QrScannerScreen()),
      ),
      GoRoute(
        path: '/categories/new',
        pageBuilder: (context, state) =>
            _page(context, const CategoryFormScreen()),
      ),
      GoRoute(
        path: '/security/pin-setup',
        pageBuilder: (context, state) =>
            _page(context, const PinSetupScreen()),
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});
