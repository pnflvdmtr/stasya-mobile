import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:what_to_eat/domain.dart';
import 'package:what_to_eat/kitchen_assistant.dart';

Map<String, dynamic> ingredient(String id, String label, num n, String unit) =>
    {'id': id, 'name': label, 'amount': n, 'unit': unit};

Map<String, dynamic> method(
  String id,
  List<String> equipment, {
  int? minutes,
  int? max,
  bool held = false,
  List<String> extra = const [],
  List<Map<String, dynamic>> ingredients = const [],
}) => {
  'id': id,
  'title': id,
  'equipment': equipment,
  'extraEquipment': extra,
  'servings': 2,
  'minutes': minutes,
  'minutesMax': max,
  'needsReview': held,
  'ingredients': ingredients,
  'steps': <String>['Шаг'],
};

Recipe recipe(
  String id,
  String title,
  List<Map<String, dynamic>> versions, {
  String? meal,
  bool pp = false,
}) => Recipe.fromJson({
  'id': id,
  'title': title,
  'category': 'Основные блюда',
  'meal': meal,
  'pp': pp,
  'versions': versions,
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Planner planner;
  final wednesday = DateTime(2026, 12, 16);
  final selection = DateTime(2026, 12, 29);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    planner = Planner(await SharedPreferences.getInstance(), [
      recipe(
        'bird',
        'Филе в корзине',
        [
          method(
            'air',
            ['airfryer'],
            minutes: 25,
            max: 30,
            ingredients: [
              ingredient('chicken', 'Куриное филе', 0.4, 'кг'),
              ingredient('potato', 'Картофель', 500, 'г'),
            ],
          ),
          method(
            'combo',
            ['stove', 'airfryer'],
            minutes: 15,
            ingredients: [ingredient('fish', 'Рыба', 300, 'г')],
          ),
          method(
            'held',
            ['airfryer'],
            minutes: 5,
            held: true,
            ingredients: [ingredient('chicken', 'Куриное филе', 200, 'г')],
          ),
        ],
        meal: 'Ужин',
        pp: true,
      ),
      recipe('spice', 'Соус с куркумой', [
        method(
          'stove',
          ['stove'],
          minutes: 10,
          ingredients: [ingredient('turmeric', 'Куркума', 1, 'г')],
        ),
      ]),
      recipe('unknown', 'Курица без времени', [
        method(
          'air',
          ['airfryer'],
          ingredients: [ingredient('chicken', 'Курица', 300, 'г')],
        ),
      ], meal: 'Ужин'),
      recipe('range', 'Курица от 25 до 35', [
        method(
          'air',
          ['airfryer'],
          minutes: 25,
          max: 35,
          ingredients: [ingredient('chicken', 'Курица', 300, 'г')],
        ),
      ], meal: 'Ужин'),
      recipe('breakfast', 'Куриный омлет', [
        method(
          'air',
          ['airfryer'],
          minutes: 18,
          ingredients: [ingredient('chicken', 'Куриное филе', 100, 'г')],
        ),
      ], meal: 'Завтрак'),
    ]);
  });

  KitchenReply answer(String q, {DateTime? selected}) => kitchenAnswer(
    q,
    planner: planner,
    selectedDay: selected ?? selection,
    now: wednesday,
  );

  test(
    'finds inflected ingredients, all search terms, and only matching methods',
    () {
      final hit = answer('Что приготовить из курицы и картошки?');
      expect(hit.dishes.map((x) => x.$1.id), ['bird']);
      expect(hit.dishes.single.$2.map((m) => m.id), ['air']);
      expect(
        answer('Рецепт из курицы').dishes.map((x) => x.$1.id),
        isNot(contains('spice')),
      );
    },
  );

  test('respects meal, upper end of complete timing, equipment and PP', () {
    final hit = answer('ПП-ужин только в аэрогриле до 30 минут');
    expect(hit.dishes.map((x) => x.$1.id), ['bird']);
    expect(hit.dishes.single.$2.map((m) => m.id), ['air']);
    final plain = answer('Ужин в аэрогриле до 30 минут');
    expect(plain.dishes.map((x) => x.$1.id), ['bird']);
    expect(plain.dishes.single.$2.map((m) => m.id), ['air']);
    final namedBoth = answer('Ужин на плите и в аэрогриле до 30 минут');
    expect(namedBoth.dishes.single.$2.map((m) => m.id), ['combo']);
    expect(
      answer(
        'Ужин в аэрогриле без плиты до 30 мин',
      ).dishes.single.$2.map((m) => m.id),
      ['air'],
    );
  });

  test('uses home appliances for implicit appliance selection', () {
    planner.equipment.add('stove');
    expect(answer('Что приготовить из курицы?').dishes, isEmpty);
    expect(answer('Ужин в аэрогриле').dishes, isNotEmpty);
  });

  test(
    'shopping scopes relative date and current or selected week correctly',
    () async {
      planner.saveEntry(
        DateTime(2026, 12, 17),
        2,
        const Entry('bird', 'air', 4),
      );
      planner.saveEntry(
        DateTime(2026, 12, 19),
        2,
        const Entry('bird', 'air', 2),
      );
      planner.saveEntry(
        DateTime(2026, 12, 29),
        2,
        const Entry('bird', 'air', 2),
      );
      final nextDay = answer('Список покупок на завтра');
      expect(nextDay.shoppingDay, DateTime(2026, 12, 17));
      expect(nextDay.shoppingWeek, isFalse);
      expect(nextDay.shoppingText, contains('Картофель: 1000 г'));
      expect(nextDay.shoppingText, contains('Куриное филе: 800 г'));
      final current = answer('Покупки на эту неделю');
      expect(current.shoppingDay, DateTime(2026, 12, 14));
      expect(current.shoppingWeek, isTrue);
      expect(current.shoppingText, contains('Картофель: 1500 г'));
      final selected = answer('Покупки на неделю');
      expect(selected.shoppingDay, DateTime(2026, 12, 28));
      expect(selected.shoppingText, contains('Картофель: 500 г'));
      await planner.persisted;
    },
  );

  test(
    'remaining, empty, unsupported and mutating queries do not edit planner',
    () async {
      final empty = answer('Покупки на завтра');
      expect(empty.text, contains('список пуст'));
      expect(empty.shoppingText, isNull);
      final d = DateTime(2026, 12, 17);
      planner.saveEntry(d, 1, const Entry('bird', 'air', 2));
      final line = planner.shopping(d, false).first;
      planner.check(d, false, line, true);
      final before = planner.exportBackup();
      expect(
        answer('Что осталось купить завтра?').shopping.map((x) => x.key),
        isNot(contains(line.key)),
      );
      expect(answer('Отметь покупки на завтра').shopping, isEmpty);
      expect(answer('Покупки на 2 дня').shopping, isEmpty);
      expect(answer('Что купить для борща?').shopping, isEmpty);
      expect(answer('Блюдо без молока').dishes, isEmpty);
      expect(planner.exportBackup(), before);
      await planner.persisted;
    },
  );

  test(
    'real bundled catalog supports Russian chicken and short airfryer lookups',
    () async {
      final data = Recipe.decode(
        File('assets/recipes.json').readAsStringSync(),
      );
      final real = Planner(await SharedPreferences.getInstance(), data);
      final chicken = kitchenAnswer(
        'Что приготовить из курицы?',
        planner: real,
        selectedDay: wednesday,
      );
      expect(chicken.dishes, isNotEmpty);
      final quick = kitchenAnswer(
        'Ужин в аэрогриле до 30 минут',
        planner: real,
        selectedDay: wednesday,
      );
      expect(quick.dishes, isNotEmpty);
      for (final (dish, variants) in quick.dishes) {
        expect(dish.servesAt('Ужин'), isTrue);
        for (final m in variants) {
          expect(m.usesOnly('airfryer'), isTrue);
          expect(m.within(30), isTrue);
          expect(m.needsReview, isFalse);
        }
      }
    },
  );
}
