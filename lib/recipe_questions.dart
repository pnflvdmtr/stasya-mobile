import 'domain.dart';
import 'kitchen_assistant.dart';

/// The currently open card, not the most recently searched dish.
class RecipeQuestionContext {
  const RecipeQuestionContext(this.recipe, this.method, this.portions);
  final Recipe recipe;
  final Method method;
  final int portions;
}

final _tokens = RegExp(r'[а-яa-z0-9]+');
final _number = RegExp(r'^(?:\d{1,2})$');
final _quantity = RegExp(
  r'(?:^|[^а-я])(?:сколько|количество|граммов|грамм|дозировка|нужно\s+ли)(?=[^а-я]|$)',
);
final _stepSelection = RegExp(
  r'(?:шаг(?:е|а|у|ом)?|этап(?:е|а|у|ом)?)\s*(?:номер\s*|№\s*|#\s*)?(\d{1,2})\b'
  r'|\b(\d{1,2})(?:\s*[-–]?\s*(?:й|м|ом|го))?\s+(?:шаг(?:е|а|у|ом)?|этап(?:е|а|у|ом)?)',
);
final _portionSelection = RegExp(r'(?:на|для|к)\s+(\d{1,2})\s+порци[а-я]*');
final _heat = RegExp(
  r'температур|градус|°|разогре|на каком огне|на ч[её]м готов',
);
final _time = RegExp(
  r'сколько\s+(?:по\s+)?времени|сколько\s+(?:варить|жарить|тушить|запекать|готовить|печь|держать|греть)|как долго|длительност|время|таймер|минут',
);
final _cut = RegExp(
  r'нареза|нашинк|шинков|измельч|каким размером|какими кус|кубик|соломк',
);
final _stage = RegExp(
  r'когда|на каком шаге|следующ|после чего|перед чем|как добав',
);
final _appliance = RegExp(
  r'режим|программ|техник|какой прибор|на ч[её]м|мультишеф|аэрогрил|модель',
);
final _substitution = RegExp(
  r'замен|вместо|альтернатив|чем можно|если нет|можно\s+ли\s+без|обойтись|нету',
);
final _shopping = RegExp(r'покуп(?:ки|ок|ку)|закуп(?:ки|ок|ку)|купить');
final _plan = RegExp(
  r'недел|(?:^|[^а-я])(?:завтра|сегодня|послезавтра|вчера)(?=[^а-я]|$)|в меню|меню на|план питания|выходны',
);
final _generalSearch = RegExp(
  r'^(?:пп[ -]+)?(?:ужин|обед|завтрак)(?:\s|$)|подбери|(?:найди|покажи)\s+(?:блюд|рецепт|ужин|обед|завтрак)|что\s+(?:можно\s+)?приготовить\s+(?:из|на)|что\s+готовить\s+(?:из|на)|какие\s+(?:есть\s+)?(?:блюд|рецепт)',
);
final _phaseTime = RegExp(
  r'\d+\s*(?:[–-]\s*\d+)?\s*(?:мин(?:ут[а-я]*)?|час(?:а|ов)?|сек(?:унд[а-я]*)?)(?=[^а-я]|$)',
);
final _heatInStep = RegExp(
  r'\d+\s*°|средн[а-я]*\s+огн|слаб[а-я]*\s+огн|сильн[а-я]*\s+огн|не\s+кипят|слаб[а-я]*\s+кипен|(?:^|[^а-я])(?:разогрейте|разогреть)(?=[^а-я]|$)',
);
final _medical = RegExp(
  r'аллерги|аллерген|непереносим|диабет|беременност|безопасно\s+для',
);

String _stem(String token) {
  if (RegExp(r'^картофел|^картош').hasMatch(token)) return 'картофель';
  if (RegExp(r'^кур(?:иц|ин)').hasMatch(token)) return 'курица';
  if (RegExp(r'^яйц|^яиц$').hasMatch(token)) return 'яйцо';
  if (RegExp(r'^помидор|^томат').hasMatch(token)) return 'томат';
  if (RegExp(r'^огур(?:ец|ц)').hasMatch(token)) return 'огурец';
  if (RegExp(r'^сол(?:ь|и|ью)$').hasMatch(token)) return 'соль';
  if (RegExp(r'^сметан').hasMatch(token)) return 'сметана';
  if (RegExp(r'^слив(?:к|ок)').hasMatch(token)) return 'сливки';
  if (RegExp(r'^пер(?:ец|ц)').hasMatch(token)) return 'перец';
  if (RegExp(r'^свек(?:л|ол)').hasMatch(token)) return 'свекла';
  if (token.length <= 3) return token;
  final stripped = token.replaceFirst(
    RegExp(
      r'(иями|ями|ами|ого|ему|ому|ыми|ими|ая|яя|ое|ее|ий|ый|ой|ые|ие|ов|ев|ам|ям|ах|ях|ом|ем|ы|и|а|я|у|ю|е|о)$',
    ),
    '',
  );
  return stripped.length < 3 ? token : stripped;
}

Set<String> _words(String s) =>
    _tokens.allMatches(normalize(s)).map((m) => _stem(m[0]!)).toSet();

String _title(RecipeQuestionContext c) =>
    '«${c.recipe.title}», способ «${c.method.title}»';

/// For specific card intents, answer strictly from its structured data or
/// quote its actual steps. This is not a generative assistant.
KitchenReply? answerRecipeQuestion(
  String prompt,
  RecipeQuestionContext context,
) {
  final q = normalize(prompt);
  if (q.isEmpty || _plan.hasMatch(q) || _generalSearch.hasMatch(q)) return null;
  final shopping = _shopping.hasMatch(q);
  if (shopping &&
      !RegExp(
        r'эт(?:о|ого|от|ой|ому)\s+(?:блюд|рецепт)|для\s+него|для\s+не[её]|по\s+этому\s+рецепту',
      ).hasMatch(q)) {
    return null;
  }
  if (context.method.needsReview) {
    return const KitchenReply(
      'Этот способ помечен как требующий уточнения. Не подсказываю параметры готовки для непроверенного способа.',
    );
  }
  if (_medical.hasMatch(q)) {
    return const KitchenReply(
      'По карточке нельзя надёжно оценить аллергены или медицинские ограничения. Проверьте состав и маркировку продуктов; автоматической рекомендации не даю.',
    );
  }
  if (_substitution.hasMatch(q)) {
    return KitchenReply(
      'В карточке ${_title(context)} не указана проверенная замена для этого запроса. '
      'Офлайн-помощник не подбирает замену, пропорции, режим или температуру наугад. '
      'Оставьте исходный состав или выберите другой готовый рецепт.',
    );
  }
  final m = context.method;
  final requested = _portionSelection.firstMatch(q);
  final target = requested == null
      ? context.portions
      : int.parse(requested[1]!);
  if (requested != null && target < 1) {
    return const KitchenReply('Число порций должно быть больше нуля.');
  }
  if (requested != null && !m.canScale) {
    return const KitchenReply(
      'В этом способе не указан точный базовый выход, поэтому надёжно пересчитать продукты нельзя. В карточке показано исходное количество.',
    );
  }
  if (shopping) {
    final lines = combine([(m, target)]);
    final title =
        'Покупки для «${context.recipe.title}»'
        '${m.canScale ? " · $target порц." : " · исходное количество"}';
    return KitchenReply(
      '$title. Только продукты выбранного способа; меню не менялось.',
      shopping: List.unmodifiable(lines),
      shoppingText:
          '$title\n${lines.map((l) => '• ${l.name}: ${l.detail}').join('\n')}',
    );
  }

  final n = _stepSelection.firstMatch(q);
  if (n != null) {
    final selected = int.parse(n[1] ?? n[2]!);
    if (selected < 1 || selected > m.steps.length) {
      return KitchenReply('В этом способе всего ${m.steps.length} шагов.');
    }
    return KitchenReply(
      'Шаг $selected в карточке ${_title(context)}:\n${m.steps[selected - 1]}',
    );
  }

  final words = _words(q);
  final ingredientMatches = <(Ingredient, Set<String>, int)>[];
  for (final ingredient in m.ingredients) {
    final stems = _words(
      ingredient.name,
    ).where((w) => !_number.hasMatch(w)).toSet();
    final count = stems.intersection(words).length;
    if (count > 0) ingredientMatches.add((ingredient, stems, count));
  }
  ingredientMatches.sort((a, b) => b.$3.compareTo(a.$3));
  final desired = <Ingredient>[];
  final searchNames = <String>{};
  for (final (i, names, count) in ingredientMatches) {
    if (count < ingredientMatches.first.$3) continue;
    desired.add(i);
    searchNames.addAll(names.intersection(words));
  }
  final cut = _cut.hasMatch(q);
  final during = _stage.hasMatch(q);
  final timing = _time.hasMatch(q);
  final heat = _heat.hasMatch(q);
  final device = _appliance.hasMatch(q);

  if (_quantity.hasMatch(q) &&
      desired.isNotEmpty &&
      !cut &&
      !during &&
      !timing &&
      !heat) {
    final basis = m.canScale ? 'на $target порц.' : 'в исходном количестве';
    final rows = desired.map((i) => '• ${i.name}: ${m.amountFor(i, target)}');
    return KitchenReply('По составу карточки ($basis):\n${rows.join('\n')}');
  }
  if (requested != null && !cut && !during && !timing && !heat) {
    final rows = m.ingredients.map(
      (i) => '• ${i.name}: ${m.amountFor(i, target)}',
    );
    return KitchenReply(
      'Ингредиенты выбранного способа на $target порц.:\n${rows.join('\n')}',
    );
  }
  if (cut || during) {
    if (desired.isEmpty && !during) {
      return const KitchenReply(
        'Укажите продукт, например «Как нарезать лук?». Нарезку ищу в шагах открытого способа.',
      );
    }
    final hits = <String>[];
    for (final (index, step) in m.steps.indexed) {
      if ((searchNames.isEmpty ||
              _words(step).intersection(searchNames).isNotEmpty) &&
          (!cut || _cut.hasMatch(normalize(step)))) {
        hits.add('Шаг ${index + 1}. $step');
      }
    }
    if (hits.isEmpty) {
      return const KitchenReply(
        'Для этого продукта в шагах не нашёл явного указания. Не буду придумывать размер нарезки или момент добавления.',
      );
    }
    return KitchenReply(
      'Вот что указано в шагах выбранного способа:\n${hits.take(2).join('\n\n')}',
    );
  }

  if (timing || heat || device) {
    final facts = <String>[];
    if (device) {
      final tools = [
        ...m.equipment.map((x) => appliances[x] ?? x),
        ...m.extraEquipment,
      ];
      if (tools.isNotEmpty) facts.add('Техника: ${tools.join(' + ')}.');
      if (m.model case final String model when model.trim().isNotEmpty) {
        facts.add('Модель: $model.');
      }
      if (m.mode case final String mode when mode.trim().isNotEmpty) {
        facts.add('Режим: $mode.');
      }
    }
    if (heat && m.temperature != null) {
      final high = m.temperatureMax;
      final degrees = high == null || high == m.temperature
          ? '${m.temperature}'
          : '${m.temperature}–$high';
      facts.add('Температура, указанная для способа: $degrees °C.');
    }
    if (timing && m.timing != null) {
      facts.add('Время по карточке: ${m.timing}.');
    }
    final stepTimes = <String>[];
    if (timing || (heat && m.temperature == null)) {
      for (final (index, step) in m.steps.indexed) {
        if ((timing && _phaseTime.hasMatch(normalize(step))) ||
            (heat && _heatInStep.hasMatch(normalize(step)))) {
          stepTimes.add('Шаг ${index + 1}. $step');
        }
      }
    }
    if (facts.isEmpty && stepTimes.isEmpty) {
      return const KitchenReply(
        'В карточке для этого способа нет указанных параметров. Таймер, нагрев и режим не угадываю.',
      );
    }
    if (timing && m.timing == null) {
      facts.add(
        'Общее время не указано. Ниже только отдельные этапы, не общий таймер.',
      );
    }
    if (device) {
      final note = m.safetyNote;
      if (note != null && note.trim().isNotEmpty) facts.add(note);
    }
    return KitchenReply(
      [
        'По карточке ${_title(context)}:',
        ...facts,
        ...stepTimes.take(3),
      ].join('\n'),
    );
  }

  final wantsList = RegExp(
    r'состав|ингредиент|что понадобится|что нужно для|сколько чего|сколько продуктов',
  ).hasMatch(q);
  if (_quantity.hasMatch(q) &&
      desired.isEmpty &&
      !wantsList &&
      !RegExp(r'порци|выход').hasMatch(q)) {
    return const KitchenReply(
      'В составе открытого способа не нашёл указанный продукт. Количество для отсутствующего продукта не подсказываю.',
    );
  }
  if (wantsList) {
    final rows = m.ingredients.map(
      (i) => '• ${i.name}: ${m.amountFor(i, target)}',
    );
    return KitchenReply(
      'Состав выбранного способа${m.canScale ? " на $target порц." : ""}:\n${rows.join('\n')}',
    );
  }
  if (RegExp(r'порци|выход').hasMatch(q)) {
    final basis = m.canScale
        ? '$target порц.'
        : (m.servingsText ?? 'точно не указан');
    return KitchenReply('Текущий выход: $basis.');
  }
  return const KitchenReply(
    'Офлайн здесь могу показать состав, количество, нужный шаг, режим или время из открытой карточки. Например: «Сколько соли?», «Как нарезать лук?», «Что делать на шаге 2?».',
  );
}
