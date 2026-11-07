/// Raiz da identidade de sincronização.
///
/// - [nsec]: criada por esta versão — a chave privada Nostr (`nsec1…`) é a
///   raiz; o mnemônico não a reconstrói.
/// - [legacy]: criada por versões anteriores — a raiz é a masterKey (mnemônico
///   BIP39 / payload `BESTFIN:1:<hex>`) e a privkey Nostr é derivada por HKDF.
enum SyncIdentityKind { nsec, legacy }

class SyncIdentity {
  /// Nostr public key — hex, 64 chars.
  final String publicKey;
  final String? displayName;

  /// Mesma chave pública em NIP-19 (`npub1…`), para exibição.
  final String? npub;

  final SyncIdentityKind kind;

  const SyncIdentity({
    required this.publicKey,
    this.displayName,
    this.npub,
    this.kind = SyncIdentityKind.legacy,
  });
}
