import 'dart:convert';
import 'dart:io';

import 'package:bestfin/core/intelligence/domain/system_one.dart';

typedef SystemOneApiKeyProvider = Future<String?> Function();

/// Cliente HTTP para qualquer backend compatível com `/v1/systemone`.
///
/// A credencial é resolvida no momento de cada request. Assim, pode vir de
/// variável de ambiente no CLI ou de secure storage na GUI, sem entrar no
/// binário nem ficar retida na configuração do cliente.
class HttpSystemOneClient implements SystemOneClient {
  HttpSystemOneClient({
    required this.endpoint,
    this.apiKeyProvider,
    this.timeout = const Duration(seconds: 5),
    HttpClient? httpClient,
  }) : _httpClient = httpClient ?? HttpClient();

  final Uri endpoint;
  final SystemOneApiKeyProvider? apiKeyProvider;
  final Duration timeout;
  final HttpClient _httpClient;

  @override
  Future<SystemOneResponse> evaluate(SystemOneRequest request) async {
    final httpRequest = await _httpClient.postUrl(endpoint).timeout(timeout);
    httpRequest.headers.contentType = ContentType.json;
    final apiKey = (await apiKeyProvider?.call())?.trim();
    if (apiKey != null && apiKey.isNotEmpty) {
      httpRequest.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $apiKey',
      );
    }
    httpRequest.write(jsonEncode(request.toJson()));

    final response = await httpRequest.close().timeout(timeout);
    final body = await response.transform(utf8.decoder).join().timeout(timeout);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SystemOneHttpException(response.statusCode, body);
    }

    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Resposta System One inválida.');
    }
    return _parseResponse(decoded);
  }

  void close() => _httpClient.close(force: true);

  SystemOneResponse _parseResponse(Map<String, dynamic> json) {
    final model = json['model'];
    final rawAnswers = json['answers'];
    if (model is! String || rawAnswers is! Map) {
      throw const FormatException('Resposta System One incompleta.');
    }

    final answers = <String, SystemOneAnswer>{};
    for (final entry in rawAnswers.entries) {
      if (entry.key is! String || entry.value is! Map) {
        throw const FormatException('Resposta System One inválida.');
      }
      answers[entry.key as String] = SystemOneAnswer.fromJson(
        Map<String, dynamic>.from(entry.value as Map),
      );
    }

    final usage = json['usage'];
    return SystemOneResponse(
      model: model,
      answers: answers,
      inputTokens: usage is Map && usage['input_tokens'] is int
          ? usage['input_tokens'] as int
          : null,
      outputTokens: usage is Map && usage['output_tokens'] is int
          ? usage['output_tokens'] as int
          : null,
    );
  }
}

class SystemOneHttpException implements Exception {
  const SystemOneHttpException(this.statusCode, this.body);

  final int statusCode;
  final String body;

  @override
  String toString() => 'System One HTTP $statusCode';
}
