import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('in-place store refresh preserves the current profile on malformed JSON',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final profileBefore = fixture.store.runtime.profile;
    final identityBefore = fixture.store.runtime.identity.toJson();
    await LocalDatabaseService.setString('store_profile_v5', '{bad profile');

    await expectLater(
      fixture.store.runtime.reloadAllAfterDatabaseChange(),
      throwsFormatException,
    );

    expect(fixture.store.runtime.profile.name, profileBefore.name);
    expect(fixture.store.runtime.profile.toJson(), profileBefore.toJson());
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
  });
}
