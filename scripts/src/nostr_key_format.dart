import 'package:dart_nostr/dart_nostr.dart';

/// Converte bech32 (nsec/npub) para hex, se necessário.
/// Aceita hex de 64 chars em qualquer caixa (devolvido em minúsculas).
/// A mensagem de erro nunca contém a chave nem parte dela.
String toHex(String key) {
  final trimmed = key.trim();
  if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(trimmed)) {
    return trimmed.toLowerCase();
  }
  final n = Nostr()..disableLogs();
  if (trimmed.startsWith('nsec1')) {
    return n.bech32.decodeNsecKeyToPrivateKey(trimmed);
  }
  if (trimmed.startsWith('npub1')) {
    return n.bech32.decodeNpubKeyToPublicKey(trimmed);
  }
  throw ArgumentError('Formato de chave inválido');
}
