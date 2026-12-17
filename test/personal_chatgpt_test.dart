import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:what_to_eat/personal_chatgpt_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Personal sign-in binds only loopback, rejects wrong state, handles denied consent',
    () async {
      final service = PersonalChatGPT.instance;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var callbackChecked = false;
      messenger.setMockMethodCallHandler(PersonalChatGPT.channel, (call) async {
        switch (call.method) {
          case 'read':
            return null;
          case 'write':
            final saved = jsonDecode(call.arguments as String) as Map;
            expect(saved['host'], startsWith('urn:uuid:'));
            expect(saved.containsKey('access_token'), isFalse);
            return null;
          case 'browser':
            final url = Uri.parse(call.arguments as String);
            expect(url.host, 'auth.openai.com');
            final query = url.queryParameters;
            expect(query['client_id'], 'dynamic_agent_client');
            expect(query['scope'], contains('chatgpt.tokens.use.direct'));
            expect(query['code_challenge_method'], 'S256');
            expect(query['code_challenge'], hasLength(43));
            final callback = Uri.parse(query['redirect_uri']!);
            expect(callback.host, '127.0.0.1');
            expect(callback.path, '/auth/callback');
            for (final (state, expected) in [
              ('wrong', 404),
              (query['state']!, 200),
            ]) {
              final socket = await Socket.connect(callback.host, callback.port);
              try {
                socket.write(
                  'GET /auth/callback?state=$state&error=access_denied HTTP/1.1\r\nHost: ${callback.authority}\r\nConnection: close\r\n\r\n',
                );
                await socket.flush();
                final firstLine = await socket
                    .cast<List<int>>()
                    .transform(utf8.decoder)
                    .transform(const LineSplitter())
                    .first;
                expect(firstLine.split(' ')[1], '$expected');
              } finally {
                socket.destroy();
              }
            }
            callbackChecked = true;
            return false;
          default:
            return null;
        }
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(PersonalChatGPT.channel, null),
      );
      await expectLater(
        service.signIn(),
        throwsA(
          isA<PersonalChatError>().having(
            (e) => e.message,
            'message',
            contains('не разрешил'),
          ),
        ),
      );
      expect(service.connected, isFalse);
      // Browser completion races the accepted callback; callback itself is exercised.
      for (var i = 0; i < 50 && !callbackChecked; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(callbackChecked, isTrue);
    },
  );
}
