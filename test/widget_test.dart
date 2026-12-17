// ignore_for_file: deprecated_member_use
import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:what_to_eat/domain.dart';
import 'package:what_to_eat/food_art.dart' show homeIllustrationAsset;
import 'package:what_to_eat/main.dart';
import 'package:what_to_eat/kitchen_chat.dart';
import 'package:what_to_eat/recipe_questions.dart';

Recipe sample(String id, List<Map<String, dynamic>> ingredients) =>
    Recipe.fromJson({
      'id': id,
      'title': id,
      'category': 'Основные блюда',
      'versions': [
        {
          'id': 'pan',
          'title': 'На плите',
          'servings': 2,
          'minutes': 15,
          'equipment': ['stove'],
          'steps': ['Сварить.'],
          'ingredients': ingredients,
        },
      ],
    });
Map<String, dynamic> ing(String id, double? amount, String unit) => {
  'id': id,
  'name': id,
  'amount': amount,
  'unit': unit,
};

void main() {
  testWidgets('Портрет не заходит под системный вырез', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.padding = const FakeViewPadding(top: 62, bottom: 34);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetPadding);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      KitchenApp(animateCover: false, planner: Planner(prefs, [])),
    );
    await tester.pumpAndSettle();
    final rect = tester.getRect(find.byKey(const ValueKey('home-cover-image')));
    expect(rect.top, greaterThan(62));
    expect(rect.width, 393);
    final prop = tester.getRect(find.byKey(const ValueKey('home-flour-paper')));
    expect(prop.left, greaterThan(rect.left));
    expect(prop.right, lessThan(rect.center.dx));
    expect(prop.top, greaterThan(rect.top + rect.height / 2));
    expect(find.byKey(const ValueKey('nav-feedback')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Команда корзины относится ко всему открытому рецепту', () {
    expect(
      isRecipeCartCommand('добавь все ингредиенты в корзину для этого рецепта'),
      isTrue,
    );
    expect(isRecipeCartCommand('добавь в список покупок этот рецепт'), isTrue);
    expect(
      isRecipeCartCommand('добавь молоко в корзину для этого рецепта'),
      isFalse,
    );
    expect(isRecipeCartCommand('не добавляй рецепт в корзину'), isFalse);
    expect(
      isRecipeCartCommand('добавь все ингредиенты в корзину на завтра'),
      isFalse,
    );
    expect(isRecipeCartCommand('добавь в корзину только курицу'), isFalse);
  });

  test('Корзина сохраняется, не меняет меню и не удваивает продукты', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final recipe = sample('Запеканка', [
      ing('Курица', 400, 'г'),
      ing('Соль', null, ''),
    ]);
    final planner = Planner(prefs, [recipe]);
    final day = DateTime(2026, 12, 16);
    final entry = Entry(
      recipe.id,
      recipe.versions.single.id,
      4,
      servingsChosen: true,
    );
    expect(await planner.addToCart(day, entry), CartResult.saved);
    expect(await planner.addToCart(day, entry), CartResult.unchanged);
    expect(planner.entries, isEmpty);
    expect(planner.shopping(day, false).first.amount, 800);
    expect(planner.shopping(day, true).first.amount, 800);
    expect(planner.cookingStaples(day, true).single.amount, isNull);
    expect(planner.shopping(plusDays(day, 1), false), isEmpty);
    final restored = Planner(prefs, [recipe]);
    expect(restored.shopping(day, false).first.amount, 800);
    restored.saveEntry(
      day,
      0,
      Entry(recipe.id, recipe.versions.single.id, 2, servingsChosen: true),
    );
    expect(restored.shopping(day, false).first.amount, 800);
    restored.removeFromCart(day, entry);
    expect(restored.shopping(day, false).first.amount, 400);
  });

  testWidgets(
    'Команда из чата реально записывает покупки и даёт открыть список',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final recipe = sample('Запеканка', [ing('Курица', 400, 'г')]);
      final planner = Planner(prefs, [recipe]);
      final day = DateTime(2026, 12, 16);
      await tester.pumpWidget(
        MaterialApp(
          home: KitchenChatPage(
            planner: planner,
            selectedDay: day,
            history: [],
            question: RecipeQuestionContext(recipe, recipe.versions.single, 3),
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const ValueKey('kitchen-chat-input')),
        'добавь все ингредиенты в корзину для этого рецепта',
      );
      await tester.tap(find.byKey(const ValueKey('kitchen-chat-send')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ингредиенты добавлены'), findsOneWidget);
      expect(find.text('Открыть покупки'), findsOneWidget);
      expect(planner.shopping(day, false).first.amount, 600);
    },
  );

  TestWidgetsFlutterBinding.ensureInitialized();
  final a = sample('Первое', [
    ing('картофель', 0.4, 'кг'),
    ing('соль', null, ''),
  ]);
  final b = sample('Второе', [
    ing('картофель', 300, 'г'),
    ing('картофель', 2, 'шт'),
    ing('соль', null, ''),
  ]);
  final day = DateTime(2026, 12, 16);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Recipe dinner(
    String id, {
    String? meal,
    List<String> tags = const ['Ужин'],
    String appliance = 'stove',
    bool newBaseline = false,
  }) => Recipe.fromJson({
    'id': id,
    'title': id,
    'category': 'Основные блюда',
    'meal': meal,
    'mealTags': tags,
    'versions': [
      {
        'id': 'pan',
        'title': 'Способ',
        'servings': 3,
        'servingsBaselineAdded': newBaseline,
        'minutes': 15,
        'equipment': [appliance],
        'steps': ['Нарезать.', 'Приготовить.'],
        'ingredients': [ing('картофель', 300, 'г')],
      },
    ],
  });

  test('Приём пищи берётся из явного поля, тегов или категории', () {
    final breakfast = dinner('Утром', tags: ['Завтрак']);
    final supper = dinner('Вечером', tags: ['Ужин']);
    final explicit = dinner('Явный', meal: 'Обед', tags: ['Завтрак', 'Ужин']);
    expect(breakfast.defaultMeal, 0);
    expect(supper.defaultMeal, 2);
    expect(explicit.defaultMeal, 1);
    expect(a.defaultMeal, 1);
    for (final recipe in [breakfast, supper, explicit, a]) {
      expect(recipe.servesAt(meals[recipe.defaultMeal]), isTrue);
    }
  });

  test(
    'Ужины стабильны в пределах дня и предлагаются для выбранной техники',
    () async {
      final p = Planner(await SharedPreferences.getInstance(), [
        for (var i = 0; i < 7; i++) dinner('Ужин $i'),
        dinner('Не для плиты', appliance: 'oven'),
        dinner('Завтрак', tags: ['Завтрак']),
      ]);
      p.setEquipment({'stove'});
      final today = dinnerIdeas(p, day);
      expect(today.length, 3);
      expect(
        today.every((e) => e.$2.every((m) => m.usesOnly('stove'))),
        isTrue,
      );
      expect(today.map((e) => e.$1.title), isNot(contains('Завтрак')));
      expect(
        dinnerIdeas(p, day.add(const Duration(hours: 8))).map((e) => e.$1.id),
        today.map((e) => e.$1.id),
      );
      expect(
        dinnerIdeas(p, plusDays(day, 1)).map((e) => e.$1.id),
        isNot(today.map((e) => e.$1.id)),
      );
      await p.persisted;
    },
  );

  test('Добавленная база порций не уменьшает старые покупки', () async {
    final base = dinner('Новое число порций', newBaseline: true);
    final prefs = await SharedPreferences.getInstance();
    final p = Planner(prefs, [base]);
    p.saveEntry(day, 1, Entry(base.id, 'pan', 1));
    expect(p.shopping(day, false).single.amount, 300);
    expect(p.entry(day, 1)!.portionsFor(base.versions.single), 3);
    p.saveEntry(day, 1, Entry(base.id, 'pan', 1, servingsChosen: true));
    await p.persisted;
    expect(Planner(prefs, [base]).shopping(day, false).single.amount, 100);
  });

  test('Копия переносит меню, порции, технику и раздельные отметки', () async {
    final prefs = await SharedPreferences.getInstance();
    final p = Planner(prefs, [a, b]);
    p.setEquipment({'stove'});
    p.saveEntry(day, 2, Entry(a.id, 'pan', 4, servingsChosen: true));
    p.check(day, true, p.shopping(day, true).first, true);
    final snapshot = PlannerSnapshot.parse(p.exportBackup(), file: true);
    expect(
      () => PlannerSnapshot.parse(
        '{"format":"stasya-planner","version":2}',
        file: true,
      ),
      throwsFormatException,
    );
    p.saveEntry(day, 2, Entry(b.id, 'pan', 8));
    p.restore(snapshot);
    await p.persisted;
    final restored = Planner(prefs, [a, b]);
    expect(restored.equipment, {'stove'});
    expect(restored.entry(day, 2)?.recipeId, a.id);
    expect(restored.entry(day, 2)?.servings, 4);
    expect(
      restored.checked(day, true, restored.shopping(day, true).first),
      isTrue,
    );
    expect(
      restored.checked(day, false, restored.shopping(day, false).first),
      isFalse,
    );
  });

  test(
    'Повреждение копии не стирает меню, рабочий снимок восстанавливается',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final p = Planner(prefs, [a, b]);
      p.saveEntry(day, 2, Entry(a.id, 'pan', 4));
      p.saveEntry(day, 2, Entry(b.id, 'pan', 2));
      await p.persisted;
      await prefs.setString(plannerStateKey, '{broken');
      final recovered = Planner(prefs, [a, b]);
      expect(recovered.recoveredFromBackup, isTrue);
      expect(recovered.entry(day, 2)?.recipeId, a.id);
      expect(prefs.getString(plannerStateKey), '{broken');

      await prefs.setString(plannerRecoveryKey, '{also broken');
      final locked = Planner(prefs, [a, b]);
      expect(locked.loadError, isTrue);
      locked.saveEntry(day, 2, Entry(b.id, 'pan', 2));
      await locked.persisted;
      expect(prefs.getString(plannerStateKey), '{broken');
      locked.restore(
        PlannerSnapshot.parse(recovered.exportBackup(), file: true),
      );
      await locked.persisted;
      expect(Planner(prefs, [a, b]).entry(day, 2)?.recipeId, a.id);
    },
  );

  test('Отмена удаления возвращает блюдо и прежнюю отметку покупок', () async {
    final p = Planner(await SharedPreferences.getInstance(), [a, b]);
    p.saveEntry(day, 1, Entry(a.id, 'pan', 2));
    p.check(day, false, p.shopping(day, false).first, true);
    final undo = p.removeWithUndo(day, 1)!;
    expect(p.entry(day, 1), isNull);
    undo();
    expect(p.entry(day, 1)?.recipeId, a.id);
    expect(p.checked(day, false, p.shopping(day, false).first), isTrue);
    final replaced = p.removeWithUndo(day, 1)!;
    p.saveEntry(day, 1, Entry(b.id, 'pan', 2));
    replaced();
    expect(p.entry(day, 1)?.recipeId, b.id);
    await p.persisted;
  });

  testWidgets('Планирование доступно сразу и ставит завтрак по тегу', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    final r = dinner('Тестовый завтрак', tags: ['Завтрак']);
    final p = Planner(prefs, [r]);
    await tester.pumpWidget(KitchenApp(animateCover: false, planner: p));
    await tester.tap(find.byKey(const ValueKey('nav-catalog')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), r.title);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, r.title));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('open-planning')));
    await tester.pumpAndSettle();
    expect(find.text('Завтрак'), findsOneWidget);
    expect(find.byKey(const ValueKey('planned-portion-count')), findsOneWidget);
    await tester.tap(find.byTooltip('Увеличить в меню'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('planned-portion-count')))
          .data,
      '4',
    );
    await tester.tap(find.text('Добавить в меню'));
    await tester.pumpAndSettle();
    final today = DateTime.now();
    expect(p.entry(today, 0)?.servings, 4);
    expect(p.entry(today, 1), isNull);
  });

  testWidgets(
    'Портрет на главной, блюдо можно запланировать прямо на сегодня',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
      final r = dinner('Завтрак для главной', tags: ['Завтрак']);
      final notBreakfast = dinner('Только на ужин');
      final p = Planner(prefs, [r, notBreakfast]);
      await tester.pumpWidget(KitchenApp(animateCover: false, planner: p));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-portrait')), findsOneWidget);
      expect(find.text('Что приготовим'), findsOneWidget);
      final image = (await tester.runAsync(
        () => rootBundle.load(homeIllustrationAsset),
      ))!;
      expect(image.getUint32(0), 0x89504e47);
      final choose = find.byKey(const ValueKey('home-choose-dish'));
      await tester.ensureVisible(choose);
      await tester.pumpAndSettle();
      await tester.tap(choose);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('start-meal-0')));
      await tester.pumpAndSettle();
      expect(find.text('Только на ужин'), findsNothing);
      await tester.tap(find.widgetWithText(ListTile, r.title));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('open-planning')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Добавить в меню'));
      await tester.pumpAndSettle();
      expect(p.entry(DateTime.now(), 0)?.recipeId, r.id);
      expect(find.byKey(const ValueKey('home-empty-menu')), findsNothing);
      expect(
        find.descendant(
          of: find.widgetWithText(Card, 'Завтрак'),
          matching: find.text(r.title),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Помощник из меню действий считает покупки и не редактирует меню',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(430, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
      final p = Planner(prefs, [a, b]);
      final today = DateTime.now();
      p.saveEntry(today, 1, Entry(a.id, 'pan', 2));
      await tester.pumpWidget(KitchenApp(animateCover: false, planner: p));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('open-kitchen-assistant')),
        findsNothing,
      );
      await tester.tap(find.widgetWithText(NavigationDestination, 'Связь'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Настройки и резервные копии'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Кухонный помощник'));
      await tester.pumpAndSettle();
      expect(find.text('Локальный режим · без ChatGPT'), findsOneWidget);
      final input = find.byKey(const ValueKey('kitchen-chat-input'));
      await tester.enterText(input, 'Покупки на неделю');
      await tester.tap(find.byKey(const ValueKey('kitchen-chat-send')));
      await tester.pumpAndSettle();
      expect(find.textContaining('картофель · 400 г'), findsOneWidget);
      expect(p.entries.length, 1);
      expect(p.entry(today, 1)?.recipeId, a.id);
      await tester.tap(find.text('Открыть покупки'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckboxListTile, 'картофель'),
        findsOneWidget,
      );
      expect(
        find.text('Отметки для дня и недели ведутся отдельно.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Вопрос из рецепта учитывает порции, диктуется и озвучивается', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.binding.setSurfaceSize(const Size(430, 920));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const native = MethodChannel('com.dimych.what_to_eat/kitchen_voice');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(native, (call) async {
      calls.add(call);
      return switch (call.method) {
        'recognize' => 'Сколько картофеля?',
        'voices' => {
          'selected': 'enhanced',
          'voices': [
            {'id': 'enhanced', 'name': 'Улучшенный голос', 'quality': 1},
            {'id': 'standard', 'name': 'Стандартный голос', 'quality': 0},
          ],
        },
        _ => null,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(native, null));
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    final p = Planner(prefs, [a]);
    p.saveEntry(DateTime.now(), 0, Entry(a.id, 'pan', 3));
    await tester.pumpWidget(KitchenApp(animateCover: false, planner: p));
    await tester.pumpAndSettle();
    final edit = find.text('Изменить');
    await tester.scrollUntilVisible(
      edit,
      360,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('ask-recipe')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('active-recipe-context')), findsOneWidget);
    expect(find.text('На плите · 3 порц.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('kitchen-chat-mic')));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('kitchen-chat-input'));
    expect(
      tester.widget<TextField>(input).controller!.text,
      'Сколько картофеля?',
    );
    expect(find.textContaining('0,6 кг'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('kitchen-chat-send')));
    await tester.pumpAndSettle();
    expect(find.textContaining('0,6 кг'), findsOneWidget);
    await tester.tap(find.byTooltip('Озвучить ответ'));
    await tester.pumpAndSettle();
    expect(
      calls.where((call) => call.method == 'speak').single.arguments,
      contains('0,6 кг'),
    );
    expect(p.entry(DateTime.now(), 0)?.servings, 3);
    await tester.tap(find.byKey(const ValueKey('kitchen-voice-settings')));
    await tester.pumpAndSettle();
    expect(find.text('Улучшенный'), findsOneWidget);
    await tester.tap(find.byTooltip('Прослушать: Улучшенный голос'));
    await tester.pumpAndSettle();
    expect(
      calls.where((call) => call.method == 'previewVoice').single.arguments,
      'enhanced',
    );
    await tester.tap(find.text('Улучшенный голос'));
    await tester.pumpAndSettle();
    expect(
      calls.where((call) => call.method == 'selectVoice').single.arguments,
      'enhanced',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  test('Порции пересчитывают количество, но не «по вкусу»', () {
    final m = a.versions.single;
    expect(m.scaled(m.ingredients.first, 3), closeTo(0.6, 1e-8));
    expect(m.scaled(m.ingredients.last, 6), isNull);
    expect(quantity(1000), '1000');
    expect(quantity(12.5), '12,5');
  });

  test('Покупки складывают кг с г, отделяют штуки и объединяют «по вкусу»', () {
    final items = {
      for (final l in combine([(a.versions.single, 2), (b.versions.single, 2)]))
        l.key: l,
    };
    expect(items['картофель|г']!.amount, 700);
    expect(items['картофель|шт']!.amount, 2);
    expect(items['соль|taste']!.amount, isNull);
    expect(items.length, 3);
  });

  test(
    'Замена блюда обновляет корзину, сохранённый способ и порции переживают запуск',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final p = Planner(prefs, [a, b]);
      p.setEquipment({'stove', 'airfryer'});
      p.saveEntry(day, 1, Entry(a.id, 'pan', 2));
      p.saveEntry(day, 1, Entry(b.id, 'pan', 4));
      p.saveEntry(plusDays(day, 1), 2, Entry(a.id, 'pan', 2));
      expect(
        p.shopping(day, false).firstWhere((l) => l.key == 'картофель|г').amount,
        600,
      );
      expect(
        p.shopping(day, true).firstWhere((l) => l.key == 'картофель|г').amount,
        1000,
      );
      await p.persisted;
      final restored = Planner(prefs, [a, b]);
      expect(restored.equipment, {'stove', 'airfryer'});
      expect(restored.entry(day, 1)!.recipeId, b.id);
      expect(restored.entry(day, 1)!.methodId, 'pan');
      expect(restored.entry(day, 1)!.servings, 4);
    },
  );

  test(
    'Отметка сохраняется, пока количество не выросло; периоды независимы',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final p = Planner(prefs, [a, b]);
      ShoppingLine line(Planner source, bool week) =>
          source.shopping(day, week).firstWhere((l) => l.key == 'картофель|г');
      p.saveEntry(day, 1, Entry(a.id, 'pan', 2));
      for (final week in [false, true]) {
        p.check(day, week, line(p, week), true);
      }
      p.saveEntry(plusDays(day, 1), 2, Entry(b.id, 'pan', 2));
      expect(p.checked(day, false, line(p, false)), isTrue);
      expect(p.checked(day, true, line(p, true)), isFalse);
      p.saveEntry(day, 1, Entry(b.id, 'pan', 2)); // 400 г → 300 г.
      expect(p.checked(day, false, line(p, false)), isTrue);
      await p.persisted;
      final restored = Planner(prefs, [a, b]);
      expect(restored.checked(day, false, line(restored, false)), isTrue);
      restored.saveEntry(day, 1, Entry(a.id, 'pan', 2)); // 300 г → 400 г.
      expect(restored.checked(day, false, line(restored, false)), isFalse);
      restored.check(day, false, line(restored, false), true);
      restored.saveEntry(day, 1, null);
      restored.saveEntry(day, 1, Entry(a.id, 'pan', 2));
      expect(restored.checked(day, false, line(restored, false)), isFalse);
    },
  );

  test(
    'В JSON есть обязательные блюда, около 50 рецептов и вся техника',
    () async {
      final recipes = Recipe.decode(
        await rootBundle.loadString('assets/recipes.json'),
      );
      expect(recipes.length, greaterThanOrEqualTo(49));
      expect(recipes.map((r) => r.id).toSet().length, recipes.length);
      expect(
        recipes.map((r) => r.title),
        containsAll(['Макароны по-флотски', 'Борщ', 'Курица с картофелем']),
      );
      expect(
        recipes.where((r) => r.nutrition != null).length,
        greaterThanOrEqualTo(4),
      );
      expect(
        recipes.expand((r) => r.versions).expand((m) => m.equipment).toSet(),
        containsAll(appliances.keys),
      );
      expect(
        recipes.where((r) => r.versions.length > 1).length,
        greaterThanOrEqualTo(3),
      );
      for (final r in recipes) {
        expect(categories, contains(r.category));
        expect(r.versions, isNotEmpty);
        expect(r.versions.map((m) => m.id).toSet().length, r.versions.length);
        for (final m in r.versions) {
          expect(m.steps.length, greaterThanOrEqualTo(2));
          expect(m.ingredients, isNotEmpty);
          if (!r.id.startsWith('notion-')) {
            expect(m.servings, greaterThan(0));
            if (m.model == 'BORK U804') {
              expect(m.minutes, isNull);
            } else {
              expect(m.minutes, greaterThan(0));
            }
          }
          expect(appliances.keys, containsAll(m.equipment));
        }
      }
    },
  );

  test(
    'Снимок без личных и импортированных фото собирается с заменой обложки',
    () async {
      final manifest = (await AssetManifest.loadFromAssetBundle(
        rootBundle,
      )).listAssets();
      expect(manifest, contains(homeIllustrationAsset));
      expect(
        manifest.where((p) => p.startsWith('assets/photos/dishes/')),
        isEmpty,
      );
      expect(
        manifest.where((p) => p.startsWith('assets/photos/ingredients/')),
        isEmpty,
      );
      expect(
        manifest.where((p) => p.startsWith('assets/photos/steps/')),
        isEmpty,
      );
    },
  );

  test(
    'Импорт сохраняет диапазоны, неизвестные порции и время отдельно от ПП',
    () {
      final r = Recipe.fromJson({
        'id': 'notion-test',
        'title': 'Заправка',
        'category': 'Основные блюда',
        'pp': true,
        'versions': [
          {
            'id': 'raw',
            'title': 'Смешать',
            'servings': null,
            'servingsText': '1–2 порции',
            'minutes': null,
            'equipment': <String>[],
            'steps': ['Смешайте.', 'Охладите.'],
            'ingredients': [
              {
                'id': 'water',
                'name': 'Вода',
                'amount': 2,
                'amountMax': 3,
                'unit': 'ст. л.',
              },
            ],
          },
        ],
      });
      final m = r.versions.single;
      expect(r.pp, isTrue);
      expect(r.nutrition, isNull);
      expect(m.canScale, isFalse);
      expect(m.within(30), isFalse);
      expect(m.amountFor(m.ingredients.single, 5), '2–3 ст. л.');
      final line = combine([(m, 1), (m, 1)]).single;
      expect(line.detail, '4–6 ст. л.');
      expect(line.requiredAmount, 6);
    },
  );

  test(
    'Расширенный каталог сохраняет рецепты, составы и проверочные блокировки',
    () async {
      final catalog = Recipe.decode(
        await rootBundle.loadString('assets/recipes.json'),
      );
      final imported = catalog
          .where((r) => r.id.startsWith('notion-'))
          .toList();
      expect(imported.length, 487);
      expect(
        imported.where((r) => r.versions.every((m) => m.needsReview)).length,
        3,
      );
      expect(
        imported.where((r) => r.description?.isNotEmpty == true).length,
        imported.length,
      );
      final dressing = imported.firstWhere(
        (r) => r.title == 'Йогуртово-горчичная заправка',
      );
      final m = dressing.versions.single;
      expect(m.canScale, isFalse);
      expect(m.ingredients.first.amount, 3);
      expect(m.ingredients.first.unit, 'ст. л.');
      expect(m.steps.length, greaterThan(1));
    },
  );

  testWidgets('Главная не открывает выдачу; каталог ограничен страницами', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(410, 890));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    final recipes = (await tester.runAsync(
      () async =>
          Recipe.decode(await rootBundle.loadString('assets/recipes.json')),
    ))!;
    await tester.pumpWidget(
      KitchenApp(animateCover: false, planner: Planner(prefs, recipes)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-portrait')), findsOneWidget);
    expect(find.text('Что приготовим'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Идеи на ужин'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('nav-catalog')));
    await tester.pumpAndSettle();
    expect(find.text('Идеи на ужин'), findsOneWidget);
    expect(find.byType(SliverList), findsNothing);
    final showAll = find.byKey(const ValueKey('open-all-recipes'));
    await tester.ensureVisible(showAll);
    await tester.tap(showAll);
    await tester.pumpAndSettle();
    expect(find.text('Показано 1–18 из 533'), findsOneWidget);
    expect(
      tester
          .widget<SliverList>(find.byType(SliverList))
          .delegate
          .estimatedChildCount,
      18,
    );
    final home = find.byKey(const ValueKey('catalog-home'));
    await tester.ensureVisible(home);
    await tester.pumpAndSettle();
    await tester.tap(home);
    await tester.pumpAndSettle();
    expect(find.byType(SliverList), findsNothing);
    expect(find.text('Идеи на ужин'), findsOneWidget);
  });

  test(
    'При новых оценках верхняя граница времени и база порций заданы',
    () async {
      final catalog = Recipe.decode(
        await rootBundle.loadString('assets/recipes.json'),
      );
      final visible = catalog
          .expand((r) => r.versions)
          .where((m) => !m.needsReview);
      final estimated = visible.where((m) => m.servingsBaselineAdded);
      expect(estimated.length, greaterThanOrEqualTo(45));
      for (final method in estimated) {
        expect(method.canScale, isTrue);
        expect(method.servingsText, isNotEmpty);
        expect(method.minutes, greaterThan(0));
        expect(method.minutesMax, greaterThanOrEqualTo(method.minutes!));
        expect(method.timing, startsWith('≈'));
        expect(method.within(method.minutesMax! - 1), isFalse);
        expect(method.within(method.minutesMax!), isTrue);
      }
      expect(
        visible.where((m) => m.within(30)).length,
        greaterThanOrEqualTo(51),
      );
    },
  );

  test('Техника проверяется у способа, а не названия блюда', () async {
    final catalog = Recipe.decode(
      await rootBundle.loadString('assets/recipes.json'),
    );
    final totals = <String, int>{
      for (final e in appliances.keys)
        e: catalog
            .where(
              (r) => r.versions.any((m) => !m.needsReview && m.usesOnly(e)),
            )
            .length,
    };
    expect(totals, {
      'stove': 164,
      'oven': 93,
      'airfryer': 80,
      'multicooker': 73,
    });
    final mixed = catalog
        .firstWhere((r) => r.title == 'Омлет с грибами и зеленью')
        .versions
        .single;
    expect(mixed.equipment, ['stove', 'airfryer']);
    expect(mixed.usesOnly('airfryer'), isFalse);
    final optional = catalog.firstWhere(
      (r) => r.title == 'Салат из печёных овощей' && r.versions.length == 2,
    );
    expect(
      optional.versions.where((m) => m.usesOnly('airfryer')).single.temperature,
      190,
    );
    expect(
      optional.versions.where((m) => m.usesOnly('oven')).single.temperature,
      200,
    );
  });

  test('Подробные шаги и режимы соответствуют выбранной технике', () async {
    final catalog = Recipe.decode(
      await rootBundle.loadString('assets/recipes.json'),
    );
    final visible = catalog
        .expand((r) => r.versions)
        .where((m) => !m.needsReview);
    expect(visible, hasLength(541));
    expect(
      visible.every((m) => m.detailedSteps && m.steps.length >= 3),
      isTrue,
    );
    final airfryer = visible.where((m) => m.equipment.contains('airfryer'));
    expect(airfryer, hasLength(94));
    expect(airfryer.every((m) => m.detailedSteps && m.mode != null), isTrue);
    final chicken = catalog
        .firstWhere((r) => r.id == 'chicken-potato')
        .versions
        .firstWhere((m) => m.id == 'airfryer');
    expect(
      chicken.steps.join(' '),
      allOf(contains('1,5–2 см'), contains('74 °C')),
    );
    final pilaf = catalog
        .firstWhere((r) => r.id == 'pilaf')
        .versions
        .firstWhere((m) => m.id == 'multicooker');
    expect(pilaf.mode, contains('Жарка'));
    expect(pilaf.steps.join(' '), contains('соломкой'));
    final multibakers = visible.where(
      (m) =>
          m.extraEquipment.any((e) => e.toLowerCase().contains('мультипекарь')),
    );
    expect(multibakers, isNotEmpty);
    expect(multibakers.every((m) => !m.usesOnly('multicooker')), isTrue);
  });

  test('Программы привязаны к модели без импорта фотографий', () async {
    final catalog = Recipe.decode(
      await rootBundle.loadString('assets/recipes.json'),
    );
    final live = catalog.expand((r) => r.versions).where((m) => !m.needsReview);
    final g510 = live.where((m) => m.equipment.contains('airfryer'));
    final u804 = live.where((m) => m.equipment.contains('multicooker'));
    expect(g510, hasLength(94));
    expect(u804, hasLength(77));
    expect(g510.every((m) => m.model == 'BORK G510' && m.mode != null), isTrue);
    expect(
      u804.every(
        (m) => m.model == 'BORK U804' && m.mode != null && m.minutes == null,
      ),
      isTrue,
    );
    expect(live.every((m) => m.stepPhotos.isEmpty), isTrue);
  });

  testWidgets('Панель фильтров: аэрогриль исключает плиту и духовку', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(410, 890));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
    final recipes = (await tester.runAsync(
      () async =>
          Recipe.decode(await rootBundle.loadString('assets/recipes.json')),
    ))!;
    await tester.pumpWidget(
      KitchenApp(animateCover: false, planner: Planner(prefs, recipes)),
    );
    await tester.tap(find.byKey(const ValueKey('nav-catalog')));
    await tester.pumpAndSettle();
    final filters = find.byKey(const ValueKey('catalog-filter-button'));
    expect(filters, findsOneWidget);
    expect(find.text('Техника'), findsNothing);
    await tester.tap(filters);
    await tester.pumpAndSettle();
    final airfryer = find.byKey(const ValueKey('equipment-airfryer'));
    await tester.tap(airfryer);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('apply-catalog-filters')));
    await tester.pumpAndSettle();
    expect(find.text('Показано 1–18 из 80'), findsOneWidget);
    expect(find.text('Только Аэрогриль'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Омлет с грибами и зеленью');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.textContaining('Ничего не найдено'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Курица с картофелем');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final dish = find.widgetWithText(ListTile, 'Курица с картофелем').first;
    await tester.ensureVisible(dish);
    await tester.tap(dish);
    await tester.pumpAndSettle();
    expect(find.text('Аэрогриль'), findsOneWidget);
    expect(find.text('Настройки приготовления'), findsOneWidget);
    expect(find.text('Режим: CUSTOM'), findsOneWidget);
    expect(find.text('Для модели: BORK G510'), findsOneWidget);
    expect(find.text('Температура: 180 °C'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'В духовке'), findsNothing);
    expect(find.byKey(const ValueKey('step-photo-a1.jpg')), findsNothing);
  });

  testWidgets(
    'Путь через интерфейс: рожки, борщ, аэрогриль, ПП, порции и покупки после перезапуска',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1080, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final prefs = (await tester.runAsync(SharedPreferences.getInstance))!;
      final recipes = (await tester.runAsync(
        () async =>
            Recipe.decode(await rootBundle.loadString('assets/recipes.json')),
      ))!;
      final p = Planner(prefs, recipes);
      await tester.pumpWidget(KitchenApp(animateCover: false, planner: p));
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Finder catalogScroller() => find
          .descendant(
            of: find.byType(CustomScrollView),
            matching: find.byType(Scrollable),
          )
          .first;
      Future<void> catalogTop() async {
        tester.state<ScrollableState>(catalogScroller()).position.jumpTo(0);
        await tester.pumpAndSettle();
      }

      Future<void> select(String query, String dish) async {
        await catalogTop();
        await tester.enterText(find.byType(TextField), query);
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
        final result = find.widgetWithText(ListTile, dish);
        if (result.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            result,
            100,
            scrollable: catalogScroller(),
          );
        }
        await tap(result.first);
      }

      Future<void> place({int? slot}) async {
        await tap(find.byKey(const ValueKey('open-planning')));
        if (slot != null) {
          await tap(find.byType(DropdownButton<int>).last);
          await tap(find.text(meals[slot]).last);
        }
        await tap(find.text('Добавить в меню'));
      }

      await tap(find.byKey(const ValueKey('nav-catalog')));
      await select('рожки', 'Макароны по-флотски');
      await tester.scrollUntilVisible(
        find.byTooltip('Увеличить порции'),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tap(find.byTooltip('Увеличить порции'));
      final portions = int.parse(
        tester.widget<Text>(find.byKey(const ValueKey('portion-count'))).data!,
      );
      await place();
      await select('борщ', 'Борщ');
      await place(slot: 2);
      await tap(find.widgetWithText(NavigationDestination, 'Меню'));
      final adjacentDay = plusDays(
        DateTime.now(),
        DateTime.now().weekday == 7 ? -1 : 1,
      );
      await tap(find.byKey(ValueKey('home-day-${dateKey(adjacentDay)}')));
      await tap(find.text('Каталог'));
      await select('курица с картофелем', 'Курица с картофелем');
      final airfryer = recipes
          .firstWhere((r) => r.title == 'Курица с картофелем')
          .versions
          .firstWhere((m) => m.equipment.contains('airfryer'));
      if (find
          .widgetWithText(ChoiceChip, airfryer.title)
          .evaluate()
          .isNotEmpty) {
        await tap(find.widgetWithText(ChoiceChip, airfryer.title));
      }
      await place();
      await catalogTop();
      await tester.enterText(find.byType(TextField), '');
      await tester.pumpAndSettle();
      await tap(find.widgetWithText(ChoiceChip, 'ПП'));
      final pp = recipes.firstWhere((r) => r.nutrition != null);
      await select(pp.title, pp.title);
      await place(slot: 2);
      expect(
        p.entries.values.any(
          (e) =>
              e.servings == portions &&
              p.byId[e.recipeId]!.title == 'Макароны по-флотски',
        ),
        isTrue,
      );
      expect(
        p.entries.values.any(
          (e) =>
              e.methodId == airfryer.id &&
              p.byId[e.recipeId]!.title == 'Курица с картофелем',
        ),
        isTrue,
      );
      expect(p.entries.length, 4);
      await tap(find.text('Покупки'));
      final box = find.byType(CheckboxListTile).first;
      final key = tester.widget<CheckboxListTile>(box).key;
      await tap(box);
      await tester.runAsync(() => p.persisted);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        KitchenApp(animateCover: false, planner: Planner(prefs, recipes)),
      );
      await tester.pumpAndSettle();
      await tap(find.text('Покупки'));
      expect(tester.widget<CheckboxListTile>(find.byKey(key!)).value, isTrue);
    },
  );
}
