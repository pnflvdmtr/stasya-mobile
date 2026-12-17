import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:what_to_eat/domain.dart';
import 'package:what_to_eat/recipe_questions.dart';

Recipe broth({bool unknown = false, bool held = false}) => Recipe.fromJson({
  'id': 'broth',
  'title': 'Куриный суп',
  'category': 'Супы',
  'versions': [
    {
      'id': 'stove',
      'title': 'На плите',
      'servings': unknown ? null : 2,
      'minutes': unknown ? null : 25,
      'minutesMax': unknown ? null : 35,
      'equipment': ['stove'],
      'mode': 'Слабое кипение',
      'needsReview': held,
      'ingredients': [
        {'id': 'p', 'name': 'Картофель', 'amount': 300, 'unit': 'г'},
        {'id': 'o', 'name': 'Репчатый лук', 'amount': 1, 'unit': 'шт'},
        {
          'id': 's',
          'name': 'Соль',
          'amount': null,
          'unit': '',
          'quantityText': 'по вкусу',
        },
        {'id': 'w', 'name': 'Вода', 'amount': 1, 'unit': 'л'},
      ],
      'steps': [
        'Нарежьте картофель кубиками 1,5 см, лук — полукольцами.',
        'Добавьте картофель и варите 20 минут.',
        'Добавьте рубленый лук и соль.',
      ],
    },
  ],
});

RecipeQuestionContext ctx(Recipe r, int portions) =>
    RecipeQuestionContext(r, r.versions.single, portions);

void main() {
  test(
    'uses the open method, current portions and honest qualitative amounts',
    () {
      final c = ctx(broth(), 4);
      expect(
        answerRecipeQuestion('Сколько картошки?', c)!.text,
        contains('Картофель: 600 г'),
      );
      expect(
        answerRecipeQuestion('Сколько соли в этом завтраке?', c)!.text,
        contains('Соль: по вкусу'),
      );
      expect(
        answerRecipeQuestion('Сколько воды на 3 порции?', c)!.text,
        contains('Вода: 1,5 л'),
      );
    },
  );

  test('returns exact step and preparation for named ingredient', () {
    final c = ctx(broth(), 2);
    final cut = answerRecipeQuestion('Как нарезать лук?', c)!;
    expect(cut.text, contains('лук — полукольцами'));
    expect(
      answerRecipeQuestion('Что делать на шаге 2?', c)!.text,
      contains(c.method.steps[1]),
    );
    expect(
      answerRecipeQuestion('3-й шаг?', c)!.text,
      contains(c.method.steps[2]),
    );
    expect(answerRecipeQuestion('шаг 9', c)!.text, contains('3 шаг'));
  });

  test(
    'shows total range and documented stage only; no invented missing timers',
    () {
      final c = ctx(broth(), 2);
      final info = answerRecipeQuestion('Сколько времени варить?', c)!;
      expect(info.text, contains('25–35 мин'));
      expect(info.text, contains('20 минут'));
      expect(
        answerRecipeQuestion('Какой режим?', c)!.text,
        contains('Слабое кипение'),
      );
      final unknown = ctx(broth(unknown: true), 2);
      expect(
        answerRecipeQuestion('Сколько времени?', unknown)!.text,
        contains('Общее время не указано'),
      );
      expect(
        answerRecipeQuestion('На какой температуре?', unknown)!.text,
        contains('нет указанных'),
      );
      expect(
        answerRecipeQuestion('Сколько воды на 3 порции?', unknown)!.text,
        contains('пересчитать'),
      );
    },
  );

  test('never fabricates substitutions or answers for held recipes', () {
    final c = ctx(broth(), 2);
    expect(
      answerRecipeQuestion('Чем заменить лук?', c)!.text,
      contains('не указана проверенная замена'),
    );
    expect(
      answerRecipeQuestion('Есть ли аллергены?', c)!.text,
      contains('маркировку'),
    );
    expect(
      answerRecipeQuestion(
        'Как нарезать лук?',
        ctx(broth(held: true), 2),
      )!.text,
      contains('требующий уточнения'),
    );
  });

  test(
    'routes broad intent outward; only explicit current-recipe basket uses ingredients',
    () {
      final c = ctx(broth(), 4);
      expect(answerRecipeQuestion('Что приготовить из курицы?', c), isNull);
      expect(answerRecipeQuestion('Покупки на неделю', c), isNull);
      expect(answerRecipeQuestion('Что купить?', c), isNull);
      final basket = answerRecipeQuestion('Что купить для этого блюда?', c)!;
      expect(basket.shoppingText, contains('Вода: 2000 мл'));
      expect(basket.shoppingDay, isNull);
      expect(basket.shopping.map((l) => l.name), contains('Картофель'));
    },
  );

  test('actual asset answer uses data from the currently selected method', () {
    final data = Recipe.decode(File('assets/recipes.json').readAsStringSync());
    final recipe = data.firstWhere((r) => r.id == 'chicken-potato');
    final oven = recipe.versions.firstWhere(
      (m) => m.equipment.contains('oven'),
    );
    final airfryer = recipe.versions.firstWhere(
      (m) => m.equipment.contains('airfryer'),
    );
    final a = answerRecipeQuestion(
      'Какой режим и температура?',
      RecipeQuestionContext(recipe, oven, 2),
    )!;
    final b = answerRecipeQuestion(
      'Какой режим и температура?',
      RecipeQuestionContext(recipe, airfryer, 2),
    )!;
    expect(a.text, isNot(b.text));
    expect(a.text, contains('Духовка'));
    expect(b.text, contains('Аэрогриль'));
  });
}
