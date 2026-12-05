import 'package:bestfin/core/router/app_router.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extraRedirect (rotas que exigem extra)', () {
    test('extra do tipo esperado segue para a rota', () {
      expect(extraRedirect<String>('id-1', '/sync'), isNull);
      expect(extraRedirect<List<int>>(const [1, 2], '/pdf-import'), isNull);
    });

    test('sem extra (link direto, restauração) volta para a lista', () {
      expect(extraRedirect<String>(null, '/sync'), '/sync');
    });

    test('extra de outro tipo também volta para a lista', () {
      expect(extraRedirect<String>(42, '/accounts'), '/accounts');
      expect(
        extraRedirect<List<String>>(const [1, 2], '/pdf-import'),
        '/pdf-import',
      );
    });
  });
}
