import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

const issuer = 'https://auth.openai.com';
const resource = 'https://api.openai.com/v1';
const permission = 'chatgpt.tokens.use.direct';
const tokenUrl = '$issuer/api/accounts/oauth/token';
const callbackPath = '/auth/callback';

class PersonalChatError implements Exception {
  const PersonalChatError(this.message);
  final String message;
}

class PersonalChatGPT {
  PersonalChatGPT._();
  static final instance = PersonalChatGPT._();
  static const channel = MethodChannel('stasya/personal_chatgpt');
  Map<String, dynamic> db = {};
  bool loaded = false, busy = false;
  Future<String>? renewal;
  String? model;
  Map<String, dynamic> get profiles =>
      db['profiles'] as Map<String, dynamic>? ?? {};
  String? get active => db['active'] as String?;
  Map<String, dynamic>? get profile =>
      profiles[active] as Map<String, dynamic>?;
  String? get account => profile?['email'] as String?;
  bool get connected => profile?['access_token'] is String;
  Map<String, String> get accounts => {
    for (final entry in profiles.entries)
      entry.key:
          '${entry.value['email'] as String} · ${entry.key.substring(max(0, entry.key.length - 5))}',
  };

  Future<void> load() async {
    if (loaded) return;
    final value = await channel.invokeMethod<String>('read');
    db = value == null ? {} : object(value);
    loaded = true;
  }

  Future<void> save(Map<String, dynamic> data) async {
    await channel.invokeMethod<void>('write', jsonEncode(data));
    db = data;
  }

  Future<void> saveProfile(String id, Map<String, dynamic> data) => save({
    ...db,
    'profiles': {...profiles, id: data},
    'active': id,
  });

  Future<void> signIn({String? existing}) async {
    await load();
    if (busy || renewal != null) return;
    busy = true;
    HttpServer? listener;
    try {
      if (db['host'] == null) {
        final bytes = randomBytes(16);
        bytes[6] = (bytes[6] & 15) | 64;
        bytes[8] = (bytes[8] & 63) | 128;
        final hex = bytes
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        final uuid = [
          hex.substring(0, 8),
          hex.substring(8, 12),
          hex.substring(12, 16),
          hex.substring(16, 20),
          hex.substring(20),
        ].join('-');
        await save({...db, 'host': 'urn:uuid:$uuid'});
      }
      final previous = profiles[existing];
      final pending = Completer<Map<String, String>>();
      final state = randomString(),
          nonce = randomString(),
          verifier = randomString();
      final challenge = base64UrlEncode(
        sha256.convert(utf8.encode(verifier)).bytes,
      ).replaceAll('=', '');
      final bound = await HttpServer.bind(
        InternetAddress.loopbackIPv4,
        0,
        shared: false,
      );
      listener = bound;
      final callback = Uri.http('127.0.0.1:${bound.port}', callbackPath);
      var accepted = false;
      bound.listen((req) async {
        final params = req.uri.queryParameters;
        final valid =
            req.method == 'GET' &&
            req.uri.path == callbackPath &&
            req.headers.value('host') == callback.authority &&
            req.uri.queryParametersAll['state']?.length == 1 &&
            params['state'] == state &&
            !accepted;
        req.response.statusCode = valid ? 200 : 404;
        req.response.headers.set('Cache-Control', 'no-store');
        req.response.headers.contentType = ContentType.text;
        if (valid) {
          accepted = true;
          req.response.write('Return to the app to finish signing in.');
        }
        final closing = req.response.close();
        try {
          await closing;
        } catch (_) {}
        if (valid) pending.complete(params);
      });
      final url = Uri.parse('$issuer/api/accounts/authorize').replace(
        queryParameters: {
          'client_id': existing ?? 'dynamic_agent_client',
          if (existing == null) 'agent_name_hint': 'Стася готовит',
          'ext_agent_host_id': db['host'] as String,
          if (previous != null) 'login_hint': previous['email'] as String,
          'response_type': 'code',
          'redirect_uri': callback.toString(),
          'scope':
              'openid profile email offline_access resource.invoke $permission',
          'resource': resource,
          'state': state,
          'nonce': nonce,
          'code_challenge_method': 'S256',
          'code_challenge': challenge,
        },
      );
      final params =
          await Future.any([
            pending.future,
            channel
                .invokeMethod<bool>('browser', url.toString())
                .then<Map<String, String>>(
                  (_) => throw const PersonalChatError('Вход отменён.'),
                ),
          ]).timeout(
            const Duration(minutes: 4),
            onTimeout: () => throw const PersonalChatError(
              'iPhone не получил возврат от OpenAI.',
            ),
          );
      unawaited(dismiss());
      if (params.containsKey('error')) {
        throw const PersonalChatError(
          'OpenAI не разрешил вход или доступ к подписке.',
        );
      }
      final id = params['client_id'] ?? existing, code = params['code'];
      if (id == null ||
          !RegExp(r'^oaiapp_[A-Za-z0-9_-]+$').hasMatch(id) ||
          code == null ||
          code.isEmpty ||
          (existing != null && id != existing) ||
          (params['iss'] != null && params['iss'] != issuer)) {
        throw const PersonalChatError(
          'OpenAI не подтвердил регистрацию приложения.',
        );
      }
      final token = await form(tokenUrl, {
        'grant_type': 'authorization_code',
        'client_id': id,
        'code': code,
        'redirect_uri': callback.toString(),
        'code_verifier': verifier,
        'resource': resource,
      });
      final claims = await validate(token['id_token'], id, nonce);
      if (previous != null && claims['sub'] != previous['sub']) {
        throw const PersonalChatError(
          'Выбран другой аккаунт. Добавь его отдельно.',
        );
      }
      await saveProfile(
        id,
        credentials(token, {
          'email': claims['email'] as String? ?? 'Аккаунт ChatGPT',
          'sub': claims['sub'],
        }),
      );
      model = null;
    } finally {
      await listener?.close(force: true);
      await dismiss();
      busy = false;
    }
  }

  Future<void> dismiss() async {
    try {
      await channel.invokeMethod<void>('dismiss');
    } catch (_) {}
  }

  Map<String, dynamic> credentials(
    Map<String, dynamic> token,
    Map<String, dynamic> previous,
  ) {
    final access = token['access_token'],
        refresh = token['refresh_token'] ?? previous['refresh_token'];
    final scope = token['scope'] ?? previous['scope'],
        expiry = token['expires_in'];
    if (access is! String ||
        access.isEmpty ||
        refresh is! String ||
        expiry is! num ||
        expiry <= 0 ||
        scope is! String ||
        !scope.split(RegExp(r'\s+')).contains(permission)) {
      throw const PersonalChatError(
        'Подписка не разрешила запросы из этого приложения.',
      );
    }
    return {
      'email': previous['email'],
      'sub': previous['sub'],
      'access_token': access,
      'refresh_token': refresh,
      'scope': scope,
      'expires':
          DateTime.now().millisecondsSinceEpoch + (expiry * 1000).toInt(),
    };
  }

  Future<void> select(String id) async {
    if (busy || renewal != null || id == active) return;
    if (profiles[id]?['access_token'] is! String) {
      await signIn(existing: id);
    } else {
      await save({...db, 'active': id});
    }
    model = null;
  }

  Future<bool> signOut() async {
    if (busy || renewal != null) return false;
    final id = active, p = profile;
    if (id == null || p == null) return true;
    busy = true;
    var revoked = false;
    try {
      if (p['refresh_token'] case final String refresh) {
        try {
          await form('$issuer/api/accounts/oauth/revoke', {
            'client_id': id,
            'token': refresh,
            'token_type_hint': 'refresh_token',
          }, empty: true);
          revoked = true;
        } catch (_) {}
      }
      await save({
        ...db,
        'active': null,
        'profiles': {
          ...profiles,
          id: {'email': p['email'], 'sub': p['sub']},
        },
      });
      model = null;
      return revoked;
    } finally {
      busy = false;
    }
  }

  Future<String> access({bool force = false}) async {
    final p = profile, id = active;
    if (p == null || id == null || !connected) {
      throw const PersonalChatError('Сначала войди через ChatGPT.');
    }
    if (!force &&
        (p['expires'] as num) > DateTime.now().millisecondsSinceEpoch + 60000) {
      return p['access_token'] as String;
    }
    if (renewal != null) return renewal!;
    final task = () async {
      final token = await form(tokenUrl, {
        'grant_type': 'refresh_token',
        'client_id': id,
        'refresh_token': p['refresh_token'] as String,
        'resource': resource,
      });
      final fresh = credentials(token, p);
      await saveProfile(id, fresh);
      return fresh['access_token'] as String;
    }();
    renewal = task;
    try {
      return await task;
    } finally {
      renewal = null;
    }
  }

  Future<String> ask(
    List<Map<String, String>> turns,
    String instructions,
  ) async {
    var auth = await access();
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      Future<String> run() async {
        if (model == null) {
          final models = object(
            await body(
              await request(http, 'GET', '$resource/models', bearer: auth),
            ),
          )['models'];
          if (models is! List) {
            throw const PersonalChatError('Список моделей недоступен.');
          }
          for (final m in models) {
            if (m is Map && m['visibility'] == 'list' && m['slug'] is String) {
              model = m['slug'] as String;
              break;
            }
          }
        }
        if (model == null) {
          throw const PersonalChatError('В аккаунте нет доступной модели.');
        }
        final res = await request(
          http,
          'POST',
          '$resource/responses',
          bearer: auth,
          type: 'application/json',
          payload: jsonEncode({
            'model': model,
            'input': turns,
            'instructions': instructions,
            'store': false,
            'stream': true,
          }),
        );
        final answer = StringBuffer();
        var completed = false;
        await for (final line
            in res
                .transform(utf8.decoder)
                .transform(const LineSplitter())
                .timeout(const Duration(seconds: 45))) {
          if (!line.startsWith('data:')) continue;
          final payload = line.substring(5).trim();
          if (payload == '[DONE]') break;
          final event = object(payload);
          switch (event['type']) {
            case 'response.output_text.delta':
              if (event['delta'] is String) answer.write(event['delta']);
              if (answer.length > 20000) {
                throw const PersonalChatError('Ответ слишком длинный.');
              }
            case 'response.completed':
              completed = true;
            case 'response.incomplete' || 'response.failed' || 'error':
              throw const PersonalChatError(
                'ChatGPT не закончил ответ. Попробуй ещё раз.',
              );
          }
          if (completed) break;
        }
        if (!completed || answer.toString().trim().isEmpty) {
          throw const PersonalChatError('ChatGPT не вернул готовый ответ.');
        }
        return answer.toString().trim();
      }

      try {
        return await run();
      } on HttpStatusError catch (e) {
        if (e.status != 401) rethrow;
        auth = await access(force: true);
        model = null;
        return await run();
      }
    } finally {
      http.close(force: true);
    }
  }

  Future<Map<String, dynamic>> validate(
    dynamic token,
    String client,
    String nonce,
  ) async {
    const bad = PersonalChatError(
      'Не удалось подтвердить подпись аккаунта ChatGPT.',
    );
    if (token is! String) throw bad;
    final p = token.split('.');
    if (p.length != 3) throw bad;
    final hdr = object(utf8.decode(decode(p[0])));
    if (hdr['alg'] != 'RS256' || hdr['kid'] is! String) throw bad;
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final keys = object(
        await body(await request(http, 'GET', '$issuer/.well-known/jwks.json')),
      )['keys'];
      if (keys is! List) throw bad;
      final jwk = keys
          .whereType<Map>()
          .where((k) => k['kid'] == hdr['kid'] && k['kty'] == 'RSA')
          .firstOrNull;
      if (jwk == null) throw bad;
      final key = der(48, [
        ...integer(decode(jwk['n'] as String)),
        ...integer(decode(jwk['e'] as String)),
      ]);
      final valid = await channel.invokeMethod<bool>('verify', {
        'key': Uint8List.fromList(key),
        'message': Uint8List.fromList(utf8.encode(p.take(2).join('.'))),
        'signature': decode(p[2]),
      });
      final c = object(utf8.decode(decode(p[1]))),
          aud = object(utf8.decode(decode(p[1])))['aud'];
      if (valid != true ||
          c['iss'] != issuer ||
          c['nonce'] != nonce ||
          (aud != client &&
              !(aud is List &&
                  aud.contains(client) &&
                  (aud.length == 1 || c['azp'] == client))) ||
          c['exp'] is! num ||
          (c['exp'] as num) <= DateTime.now().millisecondsSinceEpoch / 1000 ||
          c['sub'] is! String ||
          (c['sub'] as String).isEmpty) {
        throw bad;
      }
      return c;
    } finally {
      http.close(force: true);
    }
  }
}

class HttpStatusError extends PersonalChatError {
  HttpStatusError(this.status)
    : super(switch (status) {
        400 =>
          'OpenAI не принял запрос. Если это вход, попробуй подключить аккаунт заново.',
        401 => 'Сеанс ChatGPT истёк. Войди снова.',
        403 => 'OpenAI не дал доступ для этого аккаунта или подключения.',
        429 => 'Лимит ChatGPT временно исчерпан. Попробуй позже.',
        _ => 'OpenAI вернул ошибку ($status).',
      });
  final int status;
}

Future<HttpClientResponse> request(
  HttpClient http,
  String method,
  String url, {
  String? bearer,
  String? type,
  String? payload,
}) async {
  final req = await http
      .openUrl(method, Uri.parse(url))
      .timeout(const Duration(seconds: 20));
  req.followRedirects = false;
  if (bearer != null) req.headers.set('Authorization', 'Bearer $bearer');
  if (type != null) req.headers.set('Content-Type', type);
  if (payload != null) req.add(utf8.encode(payload));
  final res = await req.close().timeout(const Duration(seconds: 40));
  if (res.statusCode < 200 || res.statusCode >= 300) {
    throw HttpStatusError(res.statusCode);
  }
  return res;
}

Future<String> body(HttpClientResponse res) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in res.timeout(const Duration(seconds: 20))) {
    bytes.add(chunk);
    if (bytes.length > 1048576) {
      throw const PersonalChatError('Слишком большой ответ OpenAI.');
    }
  }
  return utf8.decode(bytes.takeBytes());
}

Future<Map<String, dynamic>> form(
  String url,
  Map<String, String> fields, {
  bool empty = false,
}) async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final res = await request(
      http,
      'POST',
      url,
      type: 'application/x-www-form-urlencoded',
      payload: Uri(queryParameters: fields).query,
    );
    final text = await body(res);
    return empty ? {} : object(text);
  } finally {
    http.close(force: true);
  }
}

Map<String, dynamic> object(String s) => jsonDecode(s) as Map<String, dynamic>;
List<int> randomBytes(int count) {
  final r = Random.secure();
  return List.generate(count, (_) => r.nextInt(256));
}

String randomString() => base64UrlEncode(randomBytes(32)).replaceAll('=', '');
Uint8List decode(String s) => base64Url.decode(base64Url.normalize(s));
List<int> integer(List<int> b) {
  while (b.length > 1 && b.first == 0) {
    b = b.sublist(1);
  }
  return der(2, [if (b.first & 128 != 0) 0, ...b]);
}

List<int> der(int tag, List<int> b) {
  var n = b.length;
  if (n < 128) return [tag, n, ...b];
  final len = <int>[];
  while (n > 0) {
    len.insert(0, n & 255);
    n >>= 8;
  }
  return [tag, 128 | len.length, ...len, ...b];
}
