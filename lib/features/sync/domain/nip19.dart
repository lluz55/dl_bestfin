import 'dart:typed_data';

import 'package:dart_nostr/dart_nostr.dart';

/// NIP-19 — chaves `nsec1…` (privada) e `npub1…` (pública) em bech32 BIP-173.
///
/// O codec bech32 vem do `dart_nostr`, que já é dependência do transporte
/// Nostr; este arquivo só adiciona as validações exigidas pela identidade
/// raiz do BestFin: HRP correto, payload de exatamente 32 bytes e checksum
/// válido. Mensagens de erro nunca incluem o material da chave.
class Nip19 {
  const Nip19._();

  static const nsecHrp = 'nsec1';
  static const npubHrp = 'npub1';

  // 32 bytes → 52 palavras de 5 bits + 6 de checksum = 58 chars após o HRP.
  static final _nsecPattern = RegExp(
    r'^nsec1[qpzry9x8gf2tvdw0s3jn54khce6mua7l]{58}$',
  );
  static final _npubPattern = RegExp(
    r'^npub1[qpzry9x8gf2tvdw0s3jn54khce6mua7l]{58}$',
  );
  static final _hex32 = RegExp(r'^[0-9a-f]{64}$');

  /// Verdadeiro para qualquer conteúdo que se anuncia como `nsec1…` — sem
  /// validar checksum (use [nsecToPrivkeyBytes] para isso).
  static bool looksLikeNsec(String raw) =>
      raw.trim().toLowerCase().startsWith(nsecHrp);

  /// Codifica uma chave privada secp256k1 (hex de 64 chars) como `nsec1…`.
  static String nsecFromPrivkeyHex(String privkeyHex) {
    final hex = privkeyHex.trim().toLowerCase();
    if (!_hex32.hasMatch(hex)) {
      throw const FormatException('chave privada inválida');
    }
    return Nostr.instance.bech32.encodePrivateKeyToNsec(hex);
  }

  /// Decodifica um `nsec1…` nos 32 bytes da chave privada.
  ///
  /// Lança [FormatException] para HRP errado, tamanho diferente de 32 bytes
  /// ou checksum bech32 inválido.
  static Uint8List nsecToPrivkeyBytes(String nsec) {
    final value = nsec.trim().toLowerCase();
    if (!_nsecPattern.hasMatch(value)) {
      throw const FormatException('nsec inválido');
    }
    final String hex;
    try {
      hex = Nostr.instance.bech32.decodeNsecKeyToPrivateKey(value);
    } catch (_) {
      throw const FormatException('nsec inválido');
    }
    if (!_hex32.hasMatch(hex)) {
      throw const FormatException('nsec inválido');
    }
    return _hexToBytes(hex);
  }

  /// Chave privada em hex minúsculo (o formato do `dart_nostr`/bip340).
  static String privkeyHexFromNsec(String nsec) =>
      _bytesToHex(nsecToPrivkeyBytes(nsec));

  /// Codifica uma pubkey secp256k1 (hex de 64 chars) como `npub1…`.
  static String npubFromPubkeyHex(String pubkeyHex) {
    final hex = pubkeyHex.trim().toLowerCase();
    if (!_hex32.hasMatch(hex)) {
      throw const FormatException('chave pública inválida');
    }
    return Nostr.instance.bech32.encodePublicKeyToNpub(hex);
  }

  /// Decodifica um `npub1…` na pubkey secp256k1 em hex.
  static String pubkeyHexFromNpub(String npub) {
    final value = npub.trim().toLowerCase();
    if (!_npubPattern.hasMatch(value)) {
      throw const FormatException('npub inválido');
    }
    final String hex;
    try {
      hex = Nostr.instance.bech32.decodeNpubKeyToPublicKey(value);
    } catch (_) {
      throw const FormatException('npub inválido');
    }
    if (!_hex32.hasMatch(hex)) {
      throw const FormatException('npub inválido');
    }
    return hex;
  }

  static Uint8List _hexToBytes(String hex) {
    final bytes = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return bytes;
  }

  static String _bytesToHex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
