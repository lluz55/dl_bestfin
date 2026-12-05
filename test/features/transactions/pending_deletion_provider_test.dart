import 'package:bestfin/features/transactions/data/repositories/transaction_repository.dart';
import 'package:bestfin/features/transactions/domain/usecases/delete_transactions.dart';
import 'package:bestfin/features/transactions/presentation/providers/pending_deletion_provider.dart';
import 'package:bestfin/features/transactions/presentation/providers/transactions_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeDeleteTransactions implements DeleteTransactions {
  final List<List<String>> calls = [];
  bool fail = false;

  @override
  TransactionRepository get repository => throw UnimplementedError();

  @override
  Future<void> call(List<String> ids) async {
    calls.add(ids);
    if (fail) throw StateError('falha simulada');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeDeleteTransactions fakeDelete;
  late ProviderContainer container;

  PendingTransactionDeletionNotifier notifier() =>
      container.read(pendingTransactionDeletionProvider.notifier);
  Set<String> pending() => container.read(pendingTransactionDeletionProvider);

  setUp(() {
    fakeDelete = _FakeDeleteTransactions();
    container = ProviderContainer(
      overrides: [deleteTransactionsProvider.overrideWithValue(fakeDelete)],
    );
  });

  tearDown(() => container.dispose());

  const long = Duration(minutes: 5);
  const short = Duration(milliseconds: 20);
  Future<void> waitPast(Duration d) =>
      Future<void>.delayed(d + const Duration(milliseconds: 60));

  test('schedule esconde os ids sem tocar no banco', () {
    notifier().schedule(['a', 'b'], timeout: long);

    expect(pending(), {'a', 'b'});
    expect(fakeDelete.calls, isEmpty);
  });

  test('undo revela os ids e a exclusão nunca acontece', () async {
    final token = notifier().schedule(['a'], timeout: short);

    expect(notifier().undo(token), isTrue);
    expect(pending(), isEmpty);

    await waitPast(short);
    expect(fakeDelete.calls, isEmpty);
  });

  test('o prazo efetiva a exclusão e o undo deixa de valer', () async {
    final token = notifier().schedule(['a', 'b'], timeout: short);

    await waitPast(short);

    expect(fakeDelete.calls, [
      ['a', 'b'],
    ]);
    expect(notifier().undo(token), isFalse);
    // Continuam escondidos até o stream do banco emitir a lista nova.
    expect(pending(), {'a', 'b'});
  });

  test('commit é idempotente', () async {
    final token = notifier().schedule(['a'], timeout: long);

    expect(await notifier().commit(token), isTrue);
    expect(await notifier().commit(token), isTrue);
    expect(fakeDelete.calls, hasLength(1));
  });

  test('falha na exclusão devolve os itens para a lista', () async {
    fakeDelete.fail = true;
    final token = notifier().schedule(['a'], timeout: long);

    expect(await notifier().commit(token), isFalse);
    expect(pending(), isEmpty);
  });

  test('flush efetiva todos os lotes pendentes', () async {
    notifier().schedule(['a'], timeout: long);
    notifier().schedule(['b', 'c'], timeout: long);

    await notifier().flush();

    expect(fakeDelete.calls, [
      ['a'],
      ['b', 'c'],
    ]);
  });

  test('undo de um lote não revela ids de outro lote pendente', () {
    final first = notifier().schedule(['a'], timeout: long);
    notifier().schedule(['b'], timeout: long);

    notifier().undo(first);

    expect(pending(), {'b'});
  });
}
