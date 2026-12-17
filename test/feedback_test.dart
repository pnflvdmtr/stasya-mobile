// ignore_for_file: deprecated_member_use
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:what_to_eat/feedback.dart';

void main() {
  testWidgets(
    'Отзыв сохраняет черновик, не открывает Почту и очищается только после отправки',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      const channel = MethodChannel('stasya/feedback');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var status = 'network';
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return status;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeedbackPage(
              prefs: prefs,
              recipient: 'owner@example.com',
              endpoint: 'https://script.google.com/macros/s/test/exec',
              access: 'test-only-key',
            ),
          ),
        ),
      );
      await tester.tap(find.text('Нашёл баг'));
      final title = find.byKey(const ValueKey('feedback-title'));
      final detail = find.byKey(const ValueKey('feedback-details'));
      final send = find.byKey(const ValueKey('feedback-open-mail'));
      await tester.enterText(title, 'Порции');
      await tester.enterText(detail, 'Нажала «+», значение не изменилось.');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(calls.single.method, 'relay');
      expect(
        calls.single.arguments['url'],
        'https://script.google.com/macros/s/test/exec',
      );
      final payload =
          jsonDecode(calls.single.arguments['body'] as String) as Map;
      expect(payload['kind'], 'bug');
      expect(payload['title'], 'Порции');
      expect(payload['details'], contains('Нажала «+»'));
      expect(payload.containsKey('to'), isFalse);
      expect(prefs.getString('stasya-feedback-v1.title'), 'Порции');
      status = 'queued';
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(calls, hasLength(2));
      expect(
        (jsonDecode(calls.last.arguments['body'] as String) as Map)['id'],
        payload['id'],
      );
      expect(prefs.getString('stasya-feedback-v1.title'), isNull);
      expect(find.text('Отзыв передан на отправку.'), findsOneWidget);
    },
  );
}
