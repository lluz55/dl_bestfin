import 'dart:math';
import 'dart:typed_data';

import 'package:bestfin/features/sync/data/services/e2e_crypto_service.dart';
import 'package:bestfin/features/sync/domain/models/sync_identity.dart';
import 'package:bestfin/features/sync/domain/nip19.dart';

/// Material já derivado de uma identidade de sincronização.
class SyncKeyMaterial {
  const SyncKeyMaterial({
    required this.kind,
    required this.backupSecret,
    required this.masterKey,
    required this.nostrPrivkeyHex,
    required this.pubkeyHex,
  });

  final SyncIdentityKind kind;

  /// Único backup da identidade: `nsec1…` (kind nsec) ou o mnemônico BIP39 de
  /// 24 palavras (kind legacy). Não é derivável dos outros campos.
  final String backupSecret;

  /// Chave AES-256-GCM dos payloads e HMAC das `d`-tags de entidade.
  final Uint8List masterKey;

  /// Chave secp256k1 que assina os eventos Nostr, em hex minúsculo.
  final String nostrPrivkeyHex;

  /// Pubkey secp256k1 correspondente, em hex minúsculo.
  final String pubkeyHex;

  String get npub => Nip19.npubFromPubkeyHex(pubkeyHex);

  /// Conteúdo do QR de pareamento: a própria raiz `nsec1…` para identidades
  /// novas, ou o payload compacto legado `BESTFIN:1:<hex>` para as antigas
  /// (mantém QRs já impressos/escaneados funcionando).
  String get pairingPayload => kind == SyncIdentityKind.nsec
      ? backupSecret
      : E2ECryptoService.masterKeyToQrPayload(masterKey);
}

/// Resolve a identidade a partir de qualquer formato aceito como raiz:
///
/// 1. `nsec1…` (NIP-19) — identidade nova;
/// 2. `BESTFIN:1:<hex>` — payload de pareamento legado;
/// 3. mnemônico BIP39 de 24 palavras — legado.
///
/// Lança [FormatException] (sem material da chave na mensagem) se o conteúdo
/// não for uma identidade válida.
Future<SyncKeyMaterial> parseIdentity(String raw) async {
  final value = raw.trim();
  if (value.isEmpty) throw const FormatException('identidade vazia');

  if (Nip19.looksLikeNsec(value)) {
    final privkeyBytes = Nip19.nsecToPrivkeyBytes(value);
    final privkeyHex = E2ECryptoService.bytesToHex(privkeyBytes);
    return SyncKeyMaterial(
      kind: SyncIdentityKind.nsec,
      backupSecret: Nip19.nsecFromPrivkeyHex(privkeyHex),
      masterKey: await E2ECryptoService.deriveMasterKeyFromNsec(privkeyBytes),
      nostrPrivkeyHex: privkeyHex,
      pubkeyHex: _pubkeyOrThrow(privkeyHex),
    );
  }

  // Payload legado `BESTFIN:1:<hex>` ou mnemônico de 24 palavras.
  final mnemonic = E2ECryptoService.qrPayloadToMnemonic(value);
  if (mnemonic == null) throw const FormatException('identidade inválida');
  return legacyIdentityFromMasterKey(
    E2ECryptoService.mnemonicToMasterKey(mnemonic),
  );
}

/// Identidade legada (raiz = masterKey): privkey Nostr derivada por HKDF com
/// o salt `bestfin-nostr-v1`, exatamente como nas versões anteriores.
Future<SyncKeyMaterial> legacyIdentityFromMasterKey(Uint8List masterKey) async {
  final privkeyHex = await E2ECryptoService.deriveNostrPrivkey(masterKey);
  return SyncKeyMaterial(
    kind: SyncIdentityKind.legacy,
    backupSecret: E2ECryptoService.masterKeyToMnemonic(masterKey),
    masterKey: masterKey,
    nostrPrivkeyHex: privkeyHex,
    pubkeyHex: _pubkeyOrThrow(privkeyHex),
  );
}

/// Pubkey secp256k1 de [privkeyHex], traduzindo escalar inválido em
/// [FormatException].
///
/// O checksum bech32 valida o `nsec` como string, não o escalar: um nsec de 32
/// bytes zero (ou fora de `1..n-1`) passa em [isIdentityToken] e estoura
/// `TypeError`/`Error` dentro do `bip340.getPublicKey` — que o daemon
/// (`sync_daemon.dart`), a UI e a TUI não tratam.
String _pubkeyOrThrow(String privkeyHex) {
  try {
    return E2ECryptoService.nostrPubkeyFromPrivkey(privkeyHex);
  } catch (_) {
    throw const FormatException('identidade inválida');
  }
}

/// Gera uma identidade nova com raiz `nsec1…` (32 bytes secp256k1 aleatórios).
Future<SyncKeyMaterial> generateNsecIdentity() async {
  final rng = Random.secure();
  for (var attempt = 0; attempt < 16; attempt++) {
    final privkeyBytes = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      privkeyBytes[i] = rng.nextInt(256);
    }
    final privkeyHex = E2ECryptoService.bytesToHex(privkeyBytes);
    final String pubkeyHex;
    try {
      pubkeyHex = E2ECryptoService.nostrPubkeyFromPrivkey(privkeyHex);
    } catch (_) {
      // Escalar fora da curva (probabilidade ~2^-128) — sorteia de novo.
      continue;
    }
    return SyncKeyMaterial(
      kind: SyncIdentityKind.nsec,
      backupSecret: Nip19.nsecFromPrivkeyHex(privkeyHex),
      masterKey: await E2ECryptoService.deriveMasterKeyFromNsec(privkeyBytes),
      nostrPrivkeyHex: privkeyHex,
      pubkeyHex: pubkeyHex,
    );
  }
  throw StateError('não foi possível gerar uma chave secp256k1 válida');
}

/// Validação síncrona de formato (inclui o checksum bech32 do nsec e o
/// checksum BIP39 do mnemônico). Não deriva chaves.
bool isIdentityToken(String raw) {
  final value = raw.trim();
  if (value.isEmpty) return false;
  if (Nip19.looksLikeNsec(value)) {
    try {
      Nip19.nsecToPrivkeyBytes(value);
      return true;
    } catch (_) {
      return false;
    }
  }
  return E2ECryptoService.qrPayloadToMnemonic(value) != null;
}
