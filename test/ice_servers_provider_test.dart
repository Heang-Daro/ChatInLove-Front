import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:love_in_chat/service/IceServersProvider.dart';

void main() {
  test(
    'uses the STUN fallback when no authenticated request is configured',
    () async {
      final provider = IceServersProvider();

      final configuration = await provider.load();

      expect(configuration.relayAvailable, isFalse);
      expect(configuration.iceServers, isNotEmpty);
      expect(
        configuration.iceServers.every(
          (server) => server['urls'].toString().startsWith('stun:'),
        ),
        isTrue,
      );
    },
  );

  test('loads authenticated relay servers and caches the result', () async {
    var requestCount = 0;
    final provider = IceServersProvider(
      authorizedRequest: (sendRequest) => sendRequest('session-token'),
      httpGet: (uri, headers) async {
        requestCount++;
        expect(uri.path, '/api/calls/ice-servers');
        expect(headers['Authorization'], 'Bearer session-token');
        expect(headers['Cache-Control'], 'no-store');
        return http.Response(
          jsonEncode({
            'iceServers': [
              {
                'urls': ['turn:relay.example.test:3478'],
                'username': 'generated-user',
                'credential': 'generated-credential',
              },
            ],
            'relayAvailable': true,
          }),
          200,
        );
      },
    );

    final first = await provider.load();
    final second = await provider.load();

    expect(first.relayAvailable, isTrue);
    expect(first.iceServers.single['username'], 'generated-user');
    expect(second.iceServers, first.iceServers);
    expect(requestCount, 1);
  });

  test('falls back to STUN when the endpoint fails', () async {
    final provider = IceServersProvider(
      authorizedRequest: (sendRequest) => sendRequest('session-token'),
      httpGet: (_, _) async => http.Response('unavailable', 503),
    );

    final configuration = await provider.load();

    expect(configuration.relayAvailable, isFalse);
    expect(
      configuration.iceServers.every(
        (server) => server['urls'].toString().startsWith('stun:'),
      ),
      isTrue,
    );
  });
}
