/// Máscaras reativas dos inputs de valor e data da TUI.
///
/// Toda a lógica aqui é pura (sem stdin/stdout) para poder ser testada sem
/// TTY: o editor de linha em `term.dart` só converte teclas em dígitos e
/// delega renderização/validação para estas funções.
library;

/// Tipo de máscara aplicado por `Term.input`.
enum InputMask { none, money, date }

const int _moneyMaxDigits = 15;
const int _dateMaxDigits = 8;

final RegExp _nonDigit = RegExp(r'\D');
final RegExp _singleDigit = RegExp(r'^\d$');

/// Limite de dígitos aceito pela máscara — evita estourar `int` no valor.
int maskMaxDigits(InputMask mask) =>
    mask == InputMask.money ? _moneyMaxDigits : _dateMaxDigits;

/// Acumula um dígito no fim do buffer, ignorando qualquer outro caractere.
String appendDigit(
  String digits,
  String char, {
  int maxLength = _moneyMaxDigits,
}) {
  if (!_singleDigit.hasMatch(char)) return digits;
  if (digits.length >= maxLength) return digits;
  return '$digits$char';
}

/// Apaga o último dígito do buffer (backspace: divide o valor por 10).
String stripLastDigit(String digits) =>
    digits.isEmpty ? '' : digits.substring(0, digits.length - 1);

/// Renderiza o buffer de dígitos como valor monetário: centavos nos dois
/// últimos dígitos e separador de milhar `.`.
String moneyMaskFromDigits(String digits) {
  final clean = digits.replaceAll(_nonDigit, '');
  if (clean.isEmpty) return '';
  final cents = int.tryParse(clean) ?? 0;
  final intPart = (cents ~/ 100).toString();
  final decPart = (cents % 100).toString().padLeft(2, '0');
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buf.write('.');
    buf.write(intPart[i]);
  }
  return '$buf,$decPart';
}

/// Converte o buffer de dígitos em centavos (`''` ⇒ 0).
int moneyCentsFromDigits(String digits) {
  final clean = digits.replaceAll(_nonDigit, '');
  if (clean.isEmpty) return 0;
  return int.tryParse(clean) ?? 0;
}

/// Renderiza o buffer de dígitos como `dd/mm/aaaa`, inserindo as barras
/// progressivamente (`1` ⇒ `1`, `123` ⇒ `12/3`, `12345678` ⇒ `12/34/5678`).
String dateMaskFromDigits(String digits) {
  final clean = digits.replaceAll(_nonDigit, '');
  if (clean.length <= 2) return clean;
  final buf = StringBuffer()
    ..write(clean.substring(0, 2))
    ..write('/');
  if (clean.length <= 4) {
    buf.write(clean.substring(2));
    return buf.toString();
  }
  buf
    ..write(clean.substring(2, 4))
    ..write('/')
    ..write(clean.substring(4));
  return buf.toString();
}

/// Interpreta o buffer de dígitos como data.
///
/// 8 dígitos = `dd/mm/aaaa`; 6 = `dd/mm/aa` lido como `20aa`; 4 = `dd/mm` no
/// ano corrente de [now]. Qualquer outro tamanho ou data de calendário
/// impossível (31/02) devolve `null`.
DateTime? dateFromDigits(String digits, {DateTime? now}) {
  final clean = digits.replaceAll(_nonDigit, '');
  final today = now ?? DateTime.now();
  final int day;
  final int month;
  final int year;
  switch (clean.length) {
    case 4:
      day = int.parse(clean.substring(0, 2));
      month = int.parse(clean.substring(2, 4));
      year = today.year;
    case 6:
      day = int.parse(clean.substring(0, 2));
      month = int.parse(clean.substring(2, 4));
      year = 2000 + int.parse(clean.substring(4, 6));
    case 8:
      day = int.parse(clean.substring(0, 2));
      month = int.parse(clean.substring(2, 4));
      year = int.parse(clean.substring(4, 8));
    default:
      return null;
  }
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  final date = DateTime(year, month, day);
  if (date.year != year || date.month != month || date.day != day) return null;
  return date;
}
