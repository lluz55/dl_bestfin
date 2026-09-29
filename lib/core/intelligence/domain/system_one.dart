/// Contrato independente de fornecedor para modelos System One.
///
/// Implementações podem usar Jev remoto, Laya/Von locais ou qualquer serviço
/// compatível com o endpoint `POST /v1/systemone`.
abstract interface class SystemOneClient {
  Future<SystemOneResponse> evaluate(SystemOneRequest request);
}

class SystemOneRequest {
  const SystemOneRequest({
    required this.state,
    required this.model,
    required this.questions,
  });

  final Object state;
  final String model;
  final Map<String, SystemOneQuestion> questions;

  Map<String, Object> toJson() => {
    'state': state,
    'model': model,
    'questions': questions.map(
      (key, question) => MapEntry(key, question.toJson()),
    ),
  };
}

sealed class SystemOneQuestion {
  const SystemOneQuestion({required this.instructions});

  final Object instructions;

  Map<String, Object?> toJson();
}

class NoulQuestion extends SystemOneQuestion {
  const NoulQuestion({required super.instructions, this.criteria});

  final Map<String, Object?>? criteria;

  @override
  Map<String, Object?> toJson() => {
    'type': 'noul',
    'instructions': instructions,
    'criteria': criteria,
  };
}

class ChoiceQuestion extends SystemOneQuestion {
  const ChoiceQuestion({required super.instructions, required this.criteria});

  final Map<String, Object?> criteria;

  @override
  Map<String, Object> toJson() => {
    'type': 'choice',
    'instructions': instructions,
    'criteria': criteria,
  };
}

class ScoreQuestion extends SystemOneQuestion {
  const ScoreQuestion({required super.instructions, required this.criteria});

  final List<Object> criteria;

  @override
  Map<String, Object> toJson() => {
    'type': 'score',
    'instructions': instructions,
    'criteria': criteria,
  };
}

class SystemOneResponse {
  const SystemOneResponse({
    required this.model,
    required this.answers,
    this.inputTokens,
    this.outputTokens,
  });

  final String model;
  final Map<String, SystemOneAnswer> answers;
  final int? inputTokens;
  final int? outputTokens;
}

sealed class SystemOneAnswer {
  const SystemOneAnswer();

  factory SystemOneAnswer.fromJson(Map<String, dynamic> json) {
    switch (json['type']) {
      case 'noul':
        return NoulAnswer(_requiredDouble(json, 'noul'));
      case 'choice':
        return ChoiceAnswer(
          choice: _requiredString(json, 'choice'),
          probabilities: _doubleMap(json['probabilities']),
          confidence: _requiredDouble(json, 'confidence'),
        );
      case 'score':
        return ScoreAnswer(
          score: _requiredDouble(json, 'score'),
          probabilities: _doubleMap(json['probabilities']),
          confidence: _requiredDouble(json, 'confidence'),
        );
      default:
        throw const FormatException('Tipo de resposta System One inválido.');
    }
  }
}

class NoulAnswer extends SystemOneAnswer {
  const NoulAnswer(this.probability);

  final double probability;
}

class ChoiceAnswer extends SystemOneAnswer {
  const ChoiceAnswer({
    required this.choice,
    required this.probabilities,
    required this.confidence,
  });

  final String choice;
  final Map<String, double> probabilities;
  final double confidence;
}

class ScoreAnswer extends SystemOneAnswer {
  const ScoreAnswer({
    required this.score,
    required this.probabilities,
    required this.confidence,
  });

  final double score;
  final Map<String, double> probabilities;
  final double confidence;
}

String _requiredString(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! String) {
    throw FormatException('Campo System One inválido: $key.');
  }
  return value;
}

double _requiredDouble(Map<String, dynamic> json, String key) {
  final value = json[key];
  if (value is! num) {
    throw FormatException('Campo System One inválido: $key.');
  }
  return value.toDouble();
}

Map<String, double> _doubleMap(Object? value) {
  if (value is! Map) {
    throw const FormatException('Distribuição System One inválida.');
  }
  return value.map((key, probability) {
    if (key is! String || probability is! num) {
      throw const FormatException('Probabilidade System One inválida.');
    }
    return MapEntry(key, probability.toDouble());
  });
}
