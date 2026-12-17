import 'domain.dart';

/// Read-only result of a deterministic local cookbook or planner lookup.
class KitchenReply {
  const KitchenReply(
    this.text, {
    this.dishes = const [],
    this.shopping = const [],
    this.shoppingText,
    this.shoppingDay,
    this.shoppingWeek,
  });
  final String text;
  final List<(Recipe, List<Method>)> dishes;
  final List<ShoppingLine> shopping;
  final String? shoppingText;
  final DateTime? shoppingDay;
  final bool? shoppingWeek;
}

const _help =
    'Могу найти блюда по продуктам, технике и времени или собрать покупки из меню. '
    'Попробуйте «Что приготовить из курицы?», «Ужин в аэрогриле до 30 минут» '
    'или «Список покупок на завтра».';

final _word = RegExp(r'[а-яa-z0-9]+');
final _tools = <String, RegExp>{
  'stove': RegExp(r'^плит'),
  'oven': RegExp(r'^духовк|^духовоч'),
  'airfryer': RegExp(r'^аэрогрил|^airfryer'),
  'multicooker': RegExp(r'^мультивар|^мультишеф|^multicooker'),
};
final _meals = <String, RegExp>{
  'Завтрак': RegExp(r'^завтрак'),
  'Обед': RegExp(r'^обед'),
  'Ужин': RegExp(r'^ужин'),
};
final _time = RegExp(
  r'(?:не\s+дольше|не\s+больше|не\s+более|максимум|меньше|до|за|в\s+пределах)\s+'
  r'(\d{1,3})\s*(мин[а-я]*|час[а-я]*|ч(?=\s|$))',
);
const _stop = <String>{
  'а',
  'бы',
  'в',
  'во',
  'да',
  'дай',
  'для',
  'до',
  'за',
  'из',
  'и',
  'именно',
  'как',
  'какие',
  'ко',
  'мне',
  'мой',
  'мои',
  'можно',
  'на',
  'найди',
  'найти',
  'нам',
  'нужно',
  'нужен',
  'о',
  'от',
  'по',
  'пожалуйста',
  'покажи',
  'помоги',
  'подбери',
  'подскажи',
  'посоветуй',
  'предложи',
  'приготовить',
  'приготовь',
  'рецепт',
  'рецепты',
  'рецептов',
  'с',
  'со',
  'сварить',
  'сделать',
  'сегодня',
  'только',
  'у',
  'хочу',
  'что',
  'это',
  'быстро',
  'быстрый',
  'быстрое',
  'быстрые',
  'быстренько',
  'готовить',
  'готовится',
  'вкусное',
  'вкусный',
  'простое',
  'простой',
  'блюда',
  'блюдо',
  'блюд',
  'вариант',
  'варианты',
  'есть',
  'дома',
  'моей',
  'мою',
  'техника',
  'техники',
  'технике',
  'имеющейся',
  'доступной',
  'доступных',
};

List<String> _words(String s) =>
    _word.allMatches(normalize(s)).map((m) => m[0]!).toList();

/// Small Russian suffix rules and common aliases; never substring match
/// курица against куркума.
String _stem(String w) {
  if (RegExp(r'^кур(?:иц|ин)').hasMatch(w)) return 'курица';
  if (RegExp(r'^картофел|^картош').hasMatch(w)) return 'картофель';
  if (RegExp(r'^огур(?:ец|ц)').hasMatch(w)) return 'огурец';
  if (RegExp(r'^помидор|^томат').hasMatch(w)) return 'томат';
  if (RegExp(r'^яйц|^яиц$').hasMatch(w)) return 'яйцо';
  if (RegExp(r'^рож(?:ок|к)').hasMatch(w)) return 'рожки';
  if (RegExp(r'^макарон').hasMatch(w)) return 'макароны';
  if (RegExp(r'^греч(?:к|нев)').hasMatch(w)) return 'гречка';
  if (RegExp(r'^индей|^индюш').hasMatch(w)) return 'индейка';
  if (RegExp(r'^говя(?:д|ж)').hasMatch(w)) return 'говядина';
  if (RegExp(r'^свин(?:ин|[ыо])').hasMatch(w)) return 'свинина';
  if (w.length <= 3) return w;
  final stem = w.replaceFirst(
    RegExp(
      r'(иями|ями|ами|ого|ему|ому|ыми|ими|ая|яя|ое|ее|ий|ый|ой|ые|ие|ов|ев|ам|ям|ах|ях|ом|ем|ы|и|а|я|у|ю|е|о)$',
    ),
    '',
  );
  return stem.length < 3 ? w : stem;
}

Set<String> _stems(String s) => _words(s).map(_stem).toSet();
String? _from(String token, Map<String, RegExp> patterns) {
  for (final entry in patterns.entries) {
    if (entry.value.hasMatch(token)) return entry.key;
  }
  return null;
}

bool _whole(String s, String pattern) =>
    RegExp('(?:^|[^а-я0-9])(?:$pattern)(?=[^а-я0-9]|\$)').hasMatch(s);

bool _isShopping(String s) => _whole(
  s,
  'покупки|покупок|покупку|закупки|закупок|закупку|купить|закупить',
);

KitchenReply _shoppingAnswer(
  String q,
  Planner planner,
  DateTime selected,
  DateTime today,
) {
  if (planner.loadError) {
    return const KitchenReply(
      'Меню не удалось прочитать. Не могу надёжно составить покупки: сначала восстановите данные планировщика.',
    );
  }
  if (_whole(
        q,
        r'на\s+\d+\s+(д(?:ень|ня|ней)|недел[а-я]*)|выходные|месяц|с\s+\d+',
      ) ||
      RegExp(r'\d{1,4}[./-]\d{1,2}').hasMatch(q) ||
      _whole(
        q,
        'вчера|позавчера|понедельник|вторник|среду|четверг|пятницу|субботу|воскресенье',
      )) {
    return const KitchenReply(
      'Выберите нужную дату в меню, затем напишите «Покупки на выбранный день» или «Покупки на неделю». Также понимаю «сегодня», «завтра» и «послезавтра».',
    );
  }
  if (_whole(
        q,
        r'для\s+(?:блюда|рецепта)|для\s+\d+\s+(?:порци[а-я]*|человек)',
      ) ||
      _whole(q, r'(?:купить|покупок|покупки)\s+для')) {
    return const KitchenReply(
      'Покупки собираю из меню. Добавьте блюдо с нужным количеством порций, затем запросите покупки на этот день.',
    );
  }
  final week = _whole(q, 'недел[а-я]*');
  final tomorrow = _whole(q, 'завтра');
  final todayAsked = _whole(q, 'сегодня');
  final dayAfter = _whole(q, 'послезавтра');
  if (week && (tomorrow || dayAfter || todayAsked)) {
    return const KitchenReply(
      'Укажите один период: например, «Список покупок на завтра» или «Покупки на эту неделю».',
    );
  }
  final scoped = dayAfter
      ? plusDays(today, 2)
      : tomorrow
      ? plusDays(today, 1)
      : todayAsked || (week && _whole(q, 'эт[а-я]*|текущ[а-я]*'))
      ? today
      : week && _whole(q, 'следующ[а-я]*|будущ[а-я]*')
      ? plusDays(monday(today), 7)
      : week && _whole(q, 'прошл[а-я]*|предыдущ[а-я]*')
      ? plusDays(monday(today), -7)
      : selected;
  final start = week ? monday(scoped) : scoped;
  final period = week
      ? '${shortDate(start)}–${shortDate(plusDays(start, 6))}'
      : shortDate(start);
  final all = planner.shopping(start, week);
  final remaining = _whole(q, 'остал[а-я]*|остает[а-я]*|неотмеченн[а-я]*|еще');
  final items = remaining
      ? all.where((line) => !planner.checked(start, week, line)).toList()
      : all;
  if (items.isEmpty) {
    return KitchenReply(
      all.isEmpty
          ? 'На $period список пуст. Добавьте блюда в меню на этот период.'
          : 'На $period всё в списке уже отмечено.',
      shoppingDay: start,
      shoppingWeek: week,
    );
  }
  final heading = '${remaining ? "Осталось купить" : "Покупки"} на $period';
  return KitchenReply(
    '$heading. Список составлен из блюд в меню.',
    shopping: List.unmodifiable(items),
    shoppingText:
        '$heading\n${items.map((i) => '• ${i.name}: ${i.detail}').join('\n')}',
    shoppingDay: start,
    shoppingWeek: week,
  );
}

KitchenReply kitchenAnswer(
  String prompt, {
  required Planner planner,
  required DateTime selectedDay,
  DateTime? now,
}) {
  final q = normalize(prompt).replaceAll(RegExp(r'[^а-яa-z0-9 .,/+:-]'), ' ');
  final today = now ?? DateTime.now();
  if (q.trim().isEmpty ||
      const {'привет', 'помощь', 'что умеешь'}.contains(q.trim())) {
    return const KitchenReply(_help);
  }
  if (_whole(
    q,
    'удали|вычеркни|отметь|замени|добавь|запланируй|закажи|заказать|оплати',
  )) {
    return const KitchenReply(
      'Я только подбираю блюда и читаю меню. Изменить меню или отметить покупку можно на соответствующем экране.',
    );
  }
  if (_isShopping(q)) {
    return _shoppingAnswer(
      q,
      planner,
      plusDays(selectedDay, 0),
      plusDays(today, 0),
    );
  }
  if (_whole(
    q,
    'аллерги[а-я]*|аллерген[а-я]*|непереносимость|диабет[а-я]*|беременност[а-я]*|ккал|калори[а-я]*',
  )) {
    return const KitchenReply(
      'Я не проверяю медицинские ограничения, аллергены и калорийность запроса. Можно поискать блюдо по продуктам и проверить состав в карточке.',
    );
  }
  final maxMatch = _time.firstMatch(q);
  int? maxMinutes;
  if (maxMatch != null) {
    maxMinutes = int.parse(maxMatch[1]!);
    if (!maxMatch[2]!.startsWith('мин')) maxMinutes *= 60;
    if (maxMinutes <= 0) {
      return const KitchenReply(
        'Укажите положительный предел времени, например «до 30 минут».',
      );
    }
  } else if (_whole(q, 'мин[а-я]*|час[а-я]*|времен[а-я]*')) {
    return const KitchenReply(
      'Укажите предел в минутах или целых часах, например «Ужин до 30 минут».',
    );
  }
  final pp = _whole(q, r'пп|правильн[а-я]*\s+питани[а-я]*');
  final simplified = q
      .replaceAll(_time, ' ')
      .replaceAll(RegExp(r'правильн[а-я]*\s+питани[а-я]*'), ' ')
      .replaceAll('air fryer', 'airfryer');
  final tokens = _words(simplified);
  final requested = <String>{};
  final forbidden = <String>{};
  final mealFilters = <String>{};
  final search = <String>{};
  var homeOnly = _whole(q, 'техник[а-я]*');
  var exclusion = false;
  var justExcluded = false;
  if (tokens.contains('или')) {
    return const KitchenReply(
      'Пока ищу сочетания продуктов, а не варианты «или». Попробуйте «из курицы и картошки» или два отдельных запроса.',
    );
  }
  for (final token in tokens) {
    if (token == 'без') {
      exclusion = true;
      continue;
    }
    if (token == 'и' && justExcluded) {
      exclusion = true;
      continue;
    }
    final eq = _from(token, _tools);
    justExcluded = exclusion && eq != null;
    if (exclusion && eq == null && token != 'и') {
      return const KitchenReply(
        'Могу исключить прибор, например «ужин без духовки», но не гарантирую отсутствие ингредиентов. Проверяйте состав в карточке.',
      );
    }
    if (eq != null) {
      (exclusion ? forbidden : requested).add(eq);
      exclusion = false;
    } else if (_from(token, _meals) case final String meal) {
      mealFilters.add(meal);
    } else if (token != 'пп' && !_stop.contains(token)) {
      search.add(_stem(token));
    }
  }
  if (exclusion || search.any((t) => RegExp(r'^\d').hasMatch(t))) {
    return const KitchenReply(_help);
  }
  if (homeOnly && planner.equipment.isEmpty) {
    return const KitchenReply(
      'Домашние приборы пока не выбраны. Укажите технику в настройках или напишите, например, «Ужин в аэрогриле».',
    );
  }
  if (requested.isEmpty && planner.equipment.isNotEmpty) homeOnly = true;
  final meal = mealFilters.length == 1 ? mealFilters.single : null;
  if (requested.intersection(forbidden).isNotEmpty || mealFilters.length > 1) {
    return const KitchenReply(
      'Уточните запрос: выберите один приём пищи и не включайте прибор одновременно в обе группы.',
    );
  }

  const limit = 8;
  final matches = <(Recipe, List<Method>, int)>[];
  final sortedByTime = maxMinutes != null || _whole(q, 'быстр[а-я]*');
  int byTime(Method x, Method y) => (x.minutesMax ?? x.minutes ?? 100000)
      .compareTo(y.minutesMax ?? y.minutes ?? 100000);
  for (final recipe in planner.recipes) {
    if ((pp && !recipe.pp) || (meal != null && !recipe.servesAt(meal))) {
      continue;
    }
    final heading = _stems(
      '${recipe.title} ${recipe.category} ${recipe.pasta ?? ""}',
    );
    final compatible = <Method>[];
    for (final method in recipe.versions) {
      if (method.needsReview) continue;
      if (requested.length == 1 && !method.usesOnly(requested.single)) continue;
      if (requested.length > 1 &&
          (method.equipment.toSet().length != requested.length ||
              method.extraEquipment.isNotEmpty)) {
        continue;
      }
      if (!requested.every(method.equipment.contains) ||
          forbidden.any(method.equipment.contains)) {
        continue;
      }
      if (homeOnly &&
          (!planner.equipment.containsAll(method.equipment) ||
              method.extraEquipment.isNotEmpty)) {
        continue;
      }
      if (maxMinutes != null && !method.within(maxMinutes)) continue;
      final words = {
        ...heading,
        ..._stems(method.ingredients.map((i) => i.name).join(' ')),
      };
      if (words.containsAll(search)) compatible.add(method);
    }
    if (compatible.isEmpty) continue;
    if (sortedByTime) compatible.sort(byTime);
    matches.add((
      recipe,
      List.unmodifiable(compatible),
      search.where(heading.contains).length,
    ));
  }
  if (matches.isEmpty) {
    final timeCaveat = maxMinutes == null
        ? ''
        : ' Способы без указанного полного времени не включаю.';
    return KitchenReply(
      'В каталоге нет блюд, которые подходят под все условия.$timeCaveat Попробуйте убрать одно условие.',
    );
  }
  matches.sort((a, b) {
    final rank = b.$3.compareTo(a.$3);
    if (rank != 0) return rank;
    if (sortedByTime) {
      final time = byTime(a.$2.first, b.$2.first);
      if (time != 0) return time;
    }
    final title = normalize(a.$1.title).compareTo(normalize(b.$1.title));
    return title != 0 ? title : a.$1.id.compareTo(b.$1.id);
  });
  final sliced = matches.take(limit).map((a) => (a.$1, a.$2)).toList();
  final filters = [
    ?meal,
    if (pp) 'раздел «ПП»',
    if (requested.isNotEmpty) requested.map((e) => appliances[e]!).join(' + '),
    if (maxMinutes != null) 'до $maxMinutes мин по полному времени',
    if (homeOnly) 'домашняя техника',
  ];
  final detail = filters.isEmpty ? '' : ' Условия: ${filters.join(', ')}.';
  final more = matches.length > limit ? ' Показал первые $limit.' : '';
  return KitchenReply(
    'В каталоге по запросу: ${matches.length}.$detail$more '
    'В карточках указаны продукты и подходящие способы.',
    dishes: List.unmodifiable(sliced),
  );
}
