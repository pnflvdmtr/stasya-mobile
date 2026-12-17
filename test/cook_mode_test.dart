// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:what_to_eat/cook_mode.dart';
import 'package:what_to_eat/domain.dart';

void main() {
  test(
    'uses only documented unambiguous time and chooses beginning of range',
    () {
      final timing = CookStepTiming.fromText(
        'Готовьте при 180 °C 12–15 минут.',
      )!;
      expect(timing.lower, const Duration(minutes: 12));
      expect(timing.upper, const Duration(minutes: 15));
      expect(timing.startLabel, 'Проверить через 12 мин');
      expect(
        CookStepTiming.fromText('Прогрейте 30 секунд.')?.lower,
        const Duration(seconds: 30),
      );
      expect(
        CookStepTiming.fromText('Тушите 1 час.')?.lower,
        const Duration(hours: 1),
      );
      expect(CookStepTiming.fromText('Готовьте до 74 °C внутри.'), isNull);
      expect(
        CookStepTiming.fromText('Жарьте 3 минуты, затем тушите 20 минут.'),
        isNull,
      );
      expect(
        CookStepTiming.fromText('Жарьте по 5 минут с каждой стороны.'),
        isNull,
      );
      expect(CookStepTiming.fromText('Запекайте 1 ч 20 мин.'), isNull);
      expect(CookStepTiming.fromText('Готовьте 1,5 минуты.'), isNull);
    },
  );

  testWidgets(
    'shows one step, retains the timer on navigation and catches up on resume',
    (tester) async {
      var now = DateTime(2026, 12, 14, 12);
      final method = Method.fromJson({
        'id': 'airfryer',
        'title': 'Аэрогриль',
        'equipment': ['airfryer'],
        'steps': ['Нарежьте картофель.', 'Готовьте 12–15 минут.'],
        'model': 'BORK G510',
        'mode': 'CUSTOM',
        'temperature': 180,
        'ingredients': [],
      });
      await tester.pumpWidget(
        MaterialApp(
          home: CookModePage(
            recipeTitle: 'Картофель',
            method: method,
            now: () => now,
          ),
        ),
      );
      expect(find.text('Шаг 1 из 2'), findsOneWidget);
      expect(find.text('Готовьте 12–15 минут.'), findsNothing);
      expect(
        find.textContaining('BORK G510 · CUSTOM · 180 °C'),
        findsOneWidget,
      );
      expect(find.textContaining('Таймер'), findsNothing);
      await tester.tap(find.text('Следующий шаг'));
      await tester.pump();
      expect(find.text('Шаг 2 из 2'), findsOneWidget);
      expect(find.text('Готовьте 12–15 минут.'), findsOneWidget);
      await tester.tap(find.text('Проверить через 12 мин'));
      await tester.pump();
      expect(find.text('12:00'), findsOneWidget);
      await tester.tap(find.text('Назад'));
      await tester.pump();
      expect(find.text('Таймер · шаг 2'), findsOneWidget);
      final binding = tester.binding;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 13));
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('Пора проверить блюдо'), findsOneWidget);
      await tester.tap(find.text('Понятно'));
      await tester.pump();
      expect(find.text('Пора проверить блюдо'), findsNothing);
    },
  );
}
