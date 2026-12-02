import 'package:flutter_test/flutter_test.dart';

import 'test_support.dart';

void main() {
  test('armazena, recupera e remove credencial pela abstração', () async {
    final storage = MemoryClientTokenStorage();

    await storage.saveToken(testAccessToken);
    expect(await storage.readToken(), testAccessToken);

    await storage.deleteToken();
    expect(await storage.readToken(), isNull);
    expect(storage.writes, 1);
    expect(storage.deletes, 1);
  });
}
