// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:what_to_eat/domain.dart';
import 'package:what_to_eat/favorites.dart';
import 'package:what_to_eat/main.dart';

Recipe dish(String id, String title, String appliance, {bool held = false}) =>
    Recipe.fromJson({
      'id': id,
      'title': title,
      'category': 'Основные блюда',
      'versions': [
        {
          'id': 'method',
          'title': 'Способ',
          'servings': 2,
          'minutes': 20,
          'equipment': [appliance],
          'needsReview': held,
          'ingredients': [],
          'steps': ['Подготовьте ингредиенты.'],
        },
      ],
    });

void main() {
  test(
    'favorites survive new store instance; removing also persists',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final first = Favorites(prefs);
      expect(await first.toggle('soup'), isTrue);
      expect(Favorites(prefs).contains('soup'), isTrue);
      expect(await first.toggle('soup'), isTrue);
      expect(Favorites(prefs).contains('soup'), isFalse);
      expect(prefs.getString(plannerStateKey), isNull);
    },
  );

  test(
    'daily selection stable within date, rotates, and respects equipment',
    () async {
      SharedPreferences.setMockInitialValues({});
      final p = Planner(await SharedPreferences.getInstance(), [
        dish('a', 'Суп', 'stove'),
        dish('b', 'Мясо', 'airfryer'),
        dish('c', 'Рыба', 'oven', held: true),
      ]);
      final a = recipeOfDay(p, DateTime(2026, 12, 17));
      expect(recipeOfDay(p, DateTime(2026, 12, 17, 23))?.$1.id, a?.$1.id);
      expect(recipeOfDay(p, DateTime(2026, 12, 18))?.$1.id, isNot(a?.$1.id));
      p.equipment.add('airfryer');
      expect(recipeOfDay(p, DateTime(2026, 12, 17))?.$1.id, 'b');
      p.equipment
        ..clear()
        ..add('oven');
      expect(recipeOfDay(p, DateTime(2026, 12, 17)), isNull);
    },
  );

  testWidgets('home daily card opens recipe and catalog favorites shows it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final p = Planner(await SharedPreferences.getInstance(), [
      dish('special', 'Запеканка дня', 'oven'),
    ]);
    await tester.pumpWidget(KitchenApp(animateCover: false, planner: p));
    await tester.pumpAndSettle();
    final daily = find.byKey(const ValueKey('recipe-of-day'));
    await tester.scrollUntilVisible(daily, 200);
    await tester.ensureVisible(daily);
    await tester.pumpAndSettle();
    await tester.tap(daily);
    await tester.pumpAndSettle();
    final heart = find.byKey(const ValueKey('recipe-favorite'));
    expect(heart, findsOneWidget);
    await tester.tap(heart);
    await tester.pumpAndSettle();
    expect(p.prefs.getStringList(favoritesKey), ['special']);
    Navigator.of(tester.element(heart)).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-catalog')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('catalog-favorites')));
    await tester.pumpAndSettle();
    expect(find.text('Запеканка дня'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
