import 'package:bestfin/cli/cli_main.dart';
import 'package:bestfin/cli/sync_daemon.dart';
import 'package:bestfin/features/sync/data/services/e2e_crypto_service.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';
import 'package:bestfin/features/sync/domain/models/sync_identity.dart';
import 'package:bestfin/features/sync/domain/nip19.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keygen escreve nsec, npub e pubkey no stdout', () async {
    final out = StringBuffer();
    final err = StringBuffer();

    expect(await runKeygen(out: out, err: err), 0);

    final lines = out.toString().trimRight().split('\n');
    expect(lines.length, 3);

    expect(lines[0], startsWith('nsec: nsec1'));
    expect(lines[1], startsWith('npub: npub1'));
    expect(lines[2], startsWith('pubkey: '));

    final nsec = lines[0].substring('nsec: '.length);
    final npub = lines[1].substring('npub: '.length);
    final pubkeyHex = lines[2].substring('pubkey: '.length);

    // Par coerente: o npub/pubkey do stdout é derivado do MESMO nsec.
    final privkeyBytes = Nip19.nsecToPrivkeyBytes(nsec);
    expect(privkeyBytes.length, 32);
    final derivedPubkeyHex = E2ECryptoService.nostrPubkeyFromPrivkey(
      E2ECryptoService.bytesToHex(privkeyBytes),
    );
    expect(pubkeyHex, derivedPubkeyHex);
    expect(pubkeyHex.length, 64);
    expect(npub, Nip19.npubFromPubkeyHex(derivedPubkeyHex));

    // stderr: só o aviso de backup único — nenhum material da chave.
    final errText = err.toString().trimRight();
    expect(errText.split('\n').length, 1);
    expect(errText, contains('único backup'));
    expect(errText, isNot(contains(nsec)));
    expect(errText, isNot(contains(npub)));
    expect(errText, isNot(contains(pubkeyHex)));
  });

  test('identidade gerada por keygen é usável como raiz de sync', () async {
    final out = StringBuffer();
    await runKeygen(out: out, err: StringBuffer());

    final nsec = out.toString().split('\n').first.substring('nsec: '.length);
    final material = await parseIdentity(nsec);
    expect(material.kind, SyncIdentityKind.nsec);
    expect(material.backupSecret, nsec);
    expect(material.nostrPrivkeyHex.length, 64);
    expect(material.npub, startsWith('npub1'));
  });

  test('stdout do keygen inteiro é aceito como key-file do syncd', () async {
    final out = StringBuffer();
    await runKeygen(out: out, err: StringBuffer());
    final keyFile = out.toString();
    final nsec = keyFile.split('\n').first.substring('nsec: '.length);

    // O arquivo tem 3 linhas; a identidade é o nsec procurado no conteúdo.
    expect(keyFile.trimRight().split('\n').length, 3);
    expect(extractIdentityContent(keyFile), nsec);

    final material = await parseIdentity(extractIdentityContent(keyFile)!);
    expect(material.backupSecret, nsec);
  });

  test('keygen succeeds without accessing the database', () async {
    expect(await runCli(const ['keygen']), 0);
  });

  test('keygen rejects arguments', () async {
    expect(await runCli(const ['keygen', 'unexpected']), 2);
  });
}
