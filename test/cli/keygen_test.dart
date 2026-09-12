import 'package:flutter_test/flutter_test.dart';

import 'package:bestfin/cli/cli_main.dart';
import 'package:bestfin/features/sync/data/services/e2e_crypto_service.dart';

void main() {
  test('keygen succeeds without accessing the database', () async {
    expect(await runCli(const ['keygen']), 0);
  });

  test('generated identity payload has the syncd-compatible format', () {
    final identity = E2eCryptoService.generateIdentity();
    final payload = E2eCryptoService.masterKeyToQrPayload(identity.masterKey);

    expect(payload, matches(RegExp(r'^BESTFIN:1:[0-9A-F]{64}$')));
    expect(E2eCryptoService.qrPayloadToMnemonic(payload), identity.mnemonic);
  });

  test('keygen rejects arguments', () async {
    expect(await runCli(const ['keygen', 'unexpected']), 2);
  });
}
