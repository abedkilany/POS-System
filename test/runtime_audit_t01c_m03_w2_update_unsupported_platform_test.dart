import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/app_update_service_io.dart';

void main() {
  test('AUX-002 update check declines unsupported operating systems', () async {
    final requests = <http.Request>[];
    final service = AppUpdateService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response('{}', 200);
      }),
    );

    expect(service.isSupported, isFalse);
    expect(await service.fetchLatest(), isNull);
    expect(requests, isEmpty);
  });
}
