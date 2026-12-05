import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/features/onboarding/presentation/providers/onboarding_provider.dart';
import 'package:bestfin/features/pdf_import/data/share/shared_content_service.dart';
import 'package:bestfin/features/pdf_import/domain/models/shared_file.dart';
import 'package:bestfin/features/pdf_import/domain/services/shared_intake_policy.dart';
import 'package:bestfin/features/pdf_import/presentation/providers/shared_intake_provider.dart';
import 'package:bestfin/features/security/presentation/providers/security_provider.dart';

const _file = SharedFile(
  path: '/cache/shared_intake/comprovante.png',
  mimeType: 'image/png',
);

const _pdf = SharedFile(
  path: '/cache/shared_intake/comprovante.pdf',
  mimeType: 'application/pdf',
);

const _ofx = SharedFile(
  path: '/cache/shared_intake/extrato.ofx',
  mimeType: kSharedOfxMimeType,
);

const _csv = SharedFile(
  path: '/cache/shared_intake/extrato.csv',
  mimeType: kSharedCsvMimeType,
);

class _FakeSharedContentService implements SharedContentService {
  _FakeSharedContentService({this.initial = const <SharedFile>[]});

  final List<SharedFile> initial;
  final StreamController<List<SharedFile>> _controller =
      StreamController<List<SharedFile>>.broadcast();
  bool disposed = false;

  @override
  Future<List<SharedFile>> takeInitialFiles() async => initial;

  @override
  Stream<List<SharedFile>> get incomingFiles => _controller.stream;

  @override
  Future<void> dispose() async {
    disposed = true;
    await _controller.close();
  }

  void emit(List<SharedFile> files) => _controller.add(files);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SharedIntakeDecision', () {
    test('lote vazio não faz nada', () {
      final decision = SharedIntakeDecision.evaluate(
        files: const <SharedFile>[],
        onboardingCompleted: true,
        locked: false,
      );

      expect(decision.action, SharedIntakeAction.none);
    });

    test('onboarding incompleto descarta o conteúdo', () {
      final decision = SharedIntakeDecision.evaluate(
        files: const [_file],
        onboardingCompleted: false,
        locked: false,
      );

      expect(decision.action, SharedIntakeAction.discard);
      expect(decision.files, hasLength(1));
    });

    test('app bloqueado aguarda o desbloqueio', () {
      final decision = SharedIntakeDecision.evaluate(
        files: const [_file],
        onboardingCompleted: true,
        locked: true,
      );

      expect(decision.action, SharedIntakeAction.waitForUnlock);
    });

    test('liberado navega para a importação', () {
      final decision = SharedIntakeDecision.evaluate(
        files: const [_file],
        onboardingCompleted: true,
        locked: false,
      );

      expect(decision.action, SharedIntakeAction.navigate);
    });
  });

  group('SharedIntakeNotifier', () {
    late _FakeSharedContentService service;
    late List<List<SharedFile>> navigated;
    late List<SharedFile> discarded;
    late ProviderContainer container;

    ProviderContainer buildContainer({List<SharedFile> initial = const []}) {
      service = _FakeSharedContentService(initial: initial);
      navigated = <List<SharedFile>>[];
      discarded = <SharedFile>[];
      container = ProviderContainer(
        overrides: [
          sharedContentServiceProvider.overrideWithValue(service),
          sharedIntakeNavigatorProvider.overrideWithValue(
            (files) => navigated.add(files),
          ),
          sharedIntakeDiscarderProvider.overrideWithValue((files) async {
            discarded.addAll(files);
          }),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('com onboarding incompleto descarta e apaga os temporários', () async {
      buildContainer(initial: const [_file, _pdf]);
      container.read(onboardingCompletedProvider.notifier).set(false);

      await container.read(sharedIntakeProvider.notifier).start();

      expect(navigated, isEmpty);
      expect(discarded.map((file) => file.path), [_file.path, _pdf.path]);
      expect(container.read(sharedIntakeProvider), isEmpty);
      expect(
        container.read(sharedIntakeNoticeProvider)?.message,
        kSharedIntakeOnboardingMessage,
      );
    });

    test('bloqueado segura os arquivos e navega ao desbloquear', () async {
      buildContainer(initial: const [_file]);
      container.read(onboardingCompletedProvider.notifier).set(true);
      container.read(biometricsEnabledProvider.notifier).set(true);
      container.read(isLockedProvider.notifier).lock();

      await container.read(sharedIntakeProvider.notifier).start();

      expect(navigated, isEmpty);
      expect(discarded, isEmpty);
      expect(container.read(sharedIntakeProvider), hasLength(1));

      container.read(isLockedProvider.notifier).unlock();
      await pumpEventQueue();

      expect(navigated, hasLength(1));
      expect(navigated.single.single.path, _file.path);
      expect(discarded, isEmpty);
      expect(container.read(sharedIntakeProvider), isEmpty);
    });

    test('lock sem biometria ativa não bloqueia a navegação', () async {
      buildContainer(initial: const [_file]);
      container.read(onboardingCompletedProvider.notifier).set(true);
      container.read(biometricsEnabledProvider.notifier).set(false);
      container.read(isLockedProvider.notifier).lock();

      await container.read(sharedIntakeProvider.notifier).start();

      expect(navigated, hasLength(1));
    });

    test('arquivo recebido com o app aberto navega na hora', () async {
      buildContainer();
      container.read(onboardingCompletedProvider.notifier).set(true);
      final notifier = container.read(sharedIntakeProvider.notifier);
      await notifier.start();
      expect(navigated, isEmpty);

      service.emit(const [_pdf]);
      await pumpEventQueue();

      expect(navigated, hasLength(1));
      expect(navigated.single.single.mimeType, 'application/pdf');
    });

    test('não navega sem arquivos', () async {
      buildContainer();
      container.read(onboardingCompletedProvider.notifier).set(true);

      await container.read(sharedIntakeProvider.notifier).start();
      await pumpEventQueue();

      expect(navigated, isEmpty);
      expect(discarded, isEmpty);
    });

    test('extrato compartilhado sozinho abre a importação de extrato', () async {
      buildContainer();
      container.read(onboardingCompletedProvider.notifier).set(true);
      await container.read(sharedIntakeProvider.notifier).start();

      service.emit(const [_ofx, _csv]);
      await pumpEventQueue();

      expect(navigated, hasLength(1));
      expect(navigated.single.single.path, _ofx.path);
      expect(discarded.map((file) => file.path), [_csv.path]);
    });

    test('lote misto vai para comprovantes e descarta os extratos', () async {
      buildContainer();
      container.read(onboardingCompletedProvider.notifier).set(true);
      await container.read(sharedIntakeProvider.notifier).start();

      service.emit(const [_ofx, _pdf]);
      await pumpEventQueue();

      expect(navigated.single.map((file) => file.path), [_pdf.path]);
      expect(discarded.map((file) => file.path), [_ofx.path]);
    });
  });

  group('SharedIntakeRoute', () {
    test('só comprovantes', () {
      final route = SharedIntakeRoute.of(const [_file, _pdf]);
      expect(route.target, SharedIntakeTarget.receipts);
      expect(route.files, hasLength(2));
      expect(route.discarded, isEmpty);
    });

    test('só extratos: o primeiro abre, os demais são descartados', () {
      final route = SharedIntakeRoute.of(const [_csv, _ofx]);
      expect(route.target, SharedIntakeTarget.statement);
      expect(route.files.single.path, _csv.path);
      expect(route.discarded.single.path, _ofx.path);
    });
  });
}
