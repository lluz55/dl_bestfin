import 'package:bestfin/cli/cli_main.dart';
import 'package:bestfin/features/sync/data/services/sync_identity_parser.dart';
import 'package:bestfin/features/sync/domain/models/sync_identity.dart';
import 'package:bestfin/features/sync/domain/nip19.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('keygen escreve exatamente uma linha nsec no stdout', () async {
    final out = StringBuffer();
    final err = StringBuffer();

    expect(await runKeygen(out: out, err: err), 0);

    final lines = out.toString().trimRight().split('\n');
    expect(lines.length, 1);
    final secret = lines.single;
    expect(secret, startsWith('nsec1'));
    expect(secret.length, 63);
    expect(Nip19.nsecToPrivkeyBytes(secret).length, 32);

    // stderr: npub/pubkey em hex + aviso de backup único — sem repetir o nsec.
    expect(err.toString(), contains('npub:'));
    expect(err.toString(), contains('único backup'));
    expect(err.toString(), isNot(contains(secret)));
  });

  test('identidade gerada por keygen é usável como raiz de sync', () async {
    final out = StringBuffer();
    await runKeygen(out: out, err: StringBuffer());

    final material = await parseIdentity(out.toString().trim());
    expect(material.kind, SyncIdentityKind.nsec);
    expect(material.backupSecret, out.toString().trim());
    expect(material.nostrPrivkeyHex.length, 64);
    expect(material.npub, startsWith('npub1'));
  });

  test('keygen succeeds without accessing the database', () async {
    expect(await runCli(const ['keygen']), 0);
  });

  test('keygen rejects arguments', () async {
    expect(await runCli(const ['keygen', 'unexpected']), 2);
  });
}
