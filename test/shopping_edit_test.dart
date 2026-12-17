// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:what_to_eat/domain.dart';
import 'package:what_to_eat/main.dart';

Recipe recipe() => Recipe.fromJson({
  'id': 'stew',
  'title': 'Рагу',
  'category': 'Основные блюда',
  'versions': [
    {
      'id': 'pot',
      'title': 'На плите',
      'equipment': ['stove'],
      'servings': 2,
      'minutes': 25,
      'steps': ['Тушите 20 минут.'],
      'ingredients': [
        {'id': 'potatoes', 'name': 'Картофель', 'amount': 400, 'unit': 'г'},
        {'id': 'salt', 'name': 'Соль', 'quantityText': 'щепотка'},
        {'id': 'pepper', 'name': 'Перец чёрный', 'quantityText': 'по вкусу'},
        {'id': 'flour', 'name': 'Мука', 'amount': 7, 'unit': 'г'},
      ],
    },
  ],
});

void main() {
  test(
    'Покупки: щепотки не попадают в список, ручные позиции и правки хранятся',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final r = recipe(), d = DateTime(2026, 12, 16);
      final p = Planner(prefs, [r]);
      p.saveEntry(d, 0, const Entry('stew', 'pot', 2));
      expect(p.shopping(d, false).map((i) => i.name), ['Картофель', 'Мука']);
      expect(p.cookingStaples(d, false).map((i) => i.name), [
        'Перец чёрный',
        'Соль',
      ]);
      expect(r.versions.single.ingredients.length, 4);
      final potato = p.shopping(d, false).first;
      p.check(d, false, potato, true);
      p.setShoppingAdjustment(d, false, potato, amount: 500);
      expect(p.shopping(d, false).first.amount, 500);
      expect(p.checked(d, false, p.shopping(d, false).first), isFalse);
      expect(p.shopping(d, true).first.amount, 400);
      p.setShoppingAdjustment(d, false, p.shopping(d, false).last, hide: true);
      expect(p.hiddenShopping(d, false).single.name, 'Мука');
      expect(p.saveManualPurchase(d, 'Соль', 1, 'упак.'), isTrue);
      await p.persisted;
      final restored = Planner(prefs, [r]);
      expect(restored.shopping(d, false).map((i) => i.name), [
        'Картофель',
        'Соль',
      ]);
      expect(restored.shopping(d, true).last.name, 'Соль');
      restored.saveEntry(d, 0, const Entry('stew', 'pot', 3));
      expect(restored.shopping(d, false).first.amount, 600);
      expect(restored.hiddenShopping(d, false), isEmpty);
      final salt = restored.shopping(d, false).last;
      expect(
        restored.saveManualPurchase(d, 'Соль', 2, 'упак.', key: salt.key),
        isTrue,
      );
      expect(restored.shopping(d, false).last.amount, 2);
      restored.removeManualPurchase(salt);
      expect(restored.shopping(d, false).map((i) => i.name), [
        'Картофель',
        'Мука',
      ]);
    },
  );

  test('Очистка корзины не трогает меню и другие даты', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final r = recipe(), d = DateTime(2026, 12, 16);
    final next = plusDays(d, 1);
    final out = plusDays(d, 7);
    final p = Planner(prefs, [r]);
    const entry = Entry('stew', 'pot', 2);
    p.saveEntry(d, 0, entry);
    await p.addToCart(d, const Entry('stew', 'pot', 4));
    p.saveManualPurchase(d, 'Хлеб', 1, 'шт');
    p.saveManualPurchase(next, 'Молоко', 1, 'шт');
    p.saveManualPurchase(out, 'Рис', 1, 'шт');
    expect(await p.clearShoppingCart(d, false), isTrue);
    expect(p.entry(d, 0), entry);
    expect(p.shopping(d, false).map((i) => i.name), ['Картофель', 'Мука']);
    expect(p.cartEntries(d, true), isEmpty);
    expect(p.shopping(next, false).single.name, 'Молоко');
    expect(await p.clearShoppingCart(d, true), isTrue);
    final restored = Planner(prefs, [r]);
    expect(restored.entry(d, 0)?.recipeId, 'stew');
    expect(restored.shopping(next, false), isEmpty);
    expect(restored.shopping(out, false).single.name, 'Рис');
  });

  testWidgets('Очистка требует подтверждения и не стирает меню', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final p = Planner(prefs, [recipe()]);
    final today = DateTime.now();
    p.saveEntry(today, 0, const Entry('stew', 'pot', 2));
    p.saveManualPurchase(today, 'Хлеб', 1, 'шт');
    await tester.pumpWidget(KitchenApp(animateCover: false, planner: p));
    await tester.pumpAndSettle();
    expect(find.text('Стася готовит'), findsOneWidget);
    expect(find.byTooltip('Настройки и резервные копии'), findsNothing);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Покупки'));
    await tester.pumpAndSettle();
    final clear = find.byKey(const ValueKey('shopping-clear-cart'));
    await tester.ensureVisible(clear);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(p.shopping(today, false).any((l) => l.name == 'Хлеб'), isTrue);
    await tester.tap(clear);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Очистить'));
    await tester.pumpAndSettle();
    expect(p.shopping(today, false).map((l) => l.name), ['Картофель', 'Мука']);
    expect(find.text('03 / СПИСОК'), findsNothing);
    expect(find.byTooltip('Настройки и резервные копии'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav-feedback')));
    await tester.pumpAndSettle();
    final contacts = find.widgetWithText(FilledButton, 'Контакты');
    expect(contacts.hitTestable(), findsOneWidget);
    expect(tester.getSize(contacts).height, greaterThanOrEqualTo(54));
    expect(tester.getSize(contacts).width, greaterThan(280));
    await tester.tap(contacts);
    await tester.pumpAndSettle();
    expect(find.text('Почта'), findsOneWidget);
    expect(find.text('Telegram-канал'), findsOneWidget);
    expect(find.text('Партнёрство'), findsOneWidget);
  });

  testWidgets('Добавить руками в «Покупки»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final p = Planner(prefs, [recipe()]);
    await tester.pumpWidget(KitchenApp(animateCover: false, planner: p));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Покупки'));
    await tester.pumpAndSettle();
    final add = find.byKey(const ValueKey('shopping-add-manual'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('manual-product-name')),
      'Хлеб',
    );
    await tester.tap(find.byKey(const ValueKey('shopping-save-product')));
    await tester.pumpAndSettle();
    expect(p.shopping(DateTime.now(), false).single.name, 'Хлеб');
    expect(find.widgetWithText(CheckboxListTile, 'Хлеб'), findsOneWidget);
  });
}
