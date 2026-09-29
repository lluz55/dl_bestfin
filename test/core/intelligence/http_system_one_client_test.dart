import 'dart:convert';
import 'dart:io';

import 'package:bestfin/core/intelligence/data/http_system_one_client.dart';
import 'package:bestfin/core/intelligence/domain/system_one.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer server;

  tearDown(() async {
    await server.close(force: true);
  });

  test('envia contrato Jev-compatible e converte respostas tipadas', () async {
    Map<String, dynamic>? received;
    String? authorization;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      authorization = request.headers.value(HttpHeaders.authorizationHeader);
      received =
          jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'model': 'jev-1.13.0',
          'answers': {
            'kind': {
              'type': 'choice',
              'choice': 'expense',
              'probabilities': {'expense': 0.9, 'income': 0.1},
              'confidence': 0.8,
            },
            'urgent': {'type': 'noul', 'noul': 0.75},
            'risk': {
              'type': 'score',
              'score': 1.2,
              'probabilities': {'0': 0.1, '1': 0.6, '2': 0.3},
              'confidence': 0.7,
            },
          },
          'usage': {'input_tokens': 100, 'output_tokens': 10},
        }),
      );
      await request.response.close();
    });

    final client = HttpSystemOneClient(
      endpoint: Uri.parse(
        'http://${server.address.address}:${server.port}/v1/systemone',
      ),
      apiKeyProvider: () async => 'secret',
    );
    final response = await client.evaluate(
      const SystemOneRequest(
        state: {'phrase': 'mercado 50'},
        model: 'jev-latest',
        questions: {
          'kind': ChoiceQuestion(
            instructions: 'Classifique.',
            criteria: {'expense': 'saída', 'income': 'entrada'},
          ),
          'urgent': NoulQuestion(instructions: 'É urgente?'),
          'risk': ScoreQuestion(
            instructions: 'Avalie o risco.',
            criteria: ['baixo', 'médio', 'alto'],
          ),
        },
      ),
    );
    client.close();

    expect(authorization, 'Bearer secret');
    expect(received?['model'], 'jev-latest');
    expect((received?['questions'] as Map)['kind']['type'], 'choice');
    expect(response.model, 'jev-1.13.0');
    expect((response.answers['kind'] as ChoiceAnswer).choice, 'expense');
    expect((response.answers['urgent'] as NoulAnswer).probability, 0.75);
    expect((response.answers['risk'] as ScoreAnswer).score, 1.2);
    expect(response.inputTokens, 100);
  });

  test('erro HTTP preserva status sem expor corpo no toString', () async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      await utf8.decoder.bind(request).join();
      request.response.statusCode = 401;
      request.response.write('{"detail":"invalid secret"}');
      await request.response.close();
    });
    final client = HttpSystemOneClient(
      endpoint: Uri.parse(
        'http://${server.address.address}:${server.port}/v1/systemone',
      ),
    );

    await expectLater(
      client.evaluate(
        const SystemOneRequest(
          state: 'x',
          model: 'jev-latest',
          questions: {'q': NoulQuestion(instructions: 'Teste?')},
        ),
      ),
      throwsA(
        isA<SystemOneHttpException>()
            .having((error) => error.statusCode, 'statusCode', 401)
            .having(
              (error) => error.toString(),
              'toString',
              isNot(contains('secret')),
            ),
      ),
    );
    client.close();
  });
}
