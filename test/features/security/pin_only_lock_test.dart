import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bestfin/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:bestfin/features/security/presentation/providers/security_provider.dart';
import 'package:bestfin/features/security/presentation/screens/app_lock_screen.dart';
import 'package:bestfin/features/security/presentation/widgets/lock_overlay.dart';
import 'package:bestfin/features/security/presentation/widgets/pin_input_widget.dart';

/// Bloqueio só com PIN (tarefa 88, item 4a): no desktop Linux não há
/// `local_auth`, então o app precisa travar e destravar só com o PIN.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  const localAuth = MethodChannel('plugins.flutter.io/local_auth');
  late List<MethodCall> localAuthCalls;

  setUp(() {
    localAuthCalls = [];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secureStorage, (call) async => null);
    messenger.setMockMethodCallHandler(localAuth, (call) async {
      localAuthCalls.add(call);
      return false;
    });
  });

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(secureStorage, null);
    messenger.setMockMethodCallHandler(localAuth, null);
  });

  Future<ProviderContainer> pumpLocked(
    WidgetTester tester, {
    required bool biometrics,
    required bool pinLock,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) =>
              LockOverlay(child: child ?? const SizedBox()),
          home: const Scaffold(body: Text('home')),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.text('home')),
    );
    container.read(biometricsEnabledProvider.notifier).set(biometrics);
    container.read(pinLockEnabledProvider.notifier).set(pinLock);
    container.read(isLockedProvider.notifier).lock();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pump(const Duration(milliseconds: 400));
    return container;
  }

  testWidgets('bloqueio só-PIN mostra o teclado de PIN sem chamar local_auth', (
    tester,
  ) async {
    final container = await pumpLocked(
      tester,
      biometrics: false,
      pinLock: true,
    );

    expect(container.read(appLockEnabledProvider), isTrue);
    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(find.byType(PinInputWidget), findsOneWidget);
    expect(find.text('Usar Biometria'), findsNothing);
    expect(localAuthCalls, isEmpty);
  });

  testWidgets('sem biometria nem PIN o lock não aparece', (tester) async {
    final container = await pumpLocked(
      tester,
      biometrics: false,
      pinLock: false,
    );

    expect(container.read(appLockEnabledProvider), isFalse);
    expect(find.byType(AppLockScreen), findsNothing);
  });
}
