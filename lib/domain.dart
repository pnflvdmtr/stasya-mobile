import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const appliances = {
  'stove': 'Плита',
  'oven': 'Духовка',
  'airfryer': 'Аэрогриль',
  'multicooker': 'Мультиварка / мультишеф',
};
const categories = [
  'Все',
  'Макароны',
  'Супы',
  'Основные блюда',
  'Салаты',
  'Завтраки',
  'ПП',
];
const meals = ['Завтрак', 'Обед', 'Ужин'];
const weekdays = [
  'Понедельник',
  'Вторник',
  'Среда',
  'Четверг',
  'Пятница',
  'Суббота',
  'Воскресенье',
];
String normalize(String s) => s.toLowerCase().replaceAll('ё', 'е').trim();
String dateKey(DateTime day) => day.toIso8601String().substring(0, 10);
DateTime plusDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
DateTime monday(DateTime d) => plusDays(d, 1 - d.weekday);
String shortDate(DateTime d) =>
    '${d.day}.${d.month.toString().padLeft(2, '0')}';
String quantity(num n) => n
    .toStringAsFixed(3)
    .replaceFirst(RegExp(r'\.?0+$'), '')
    .replaceAll('.', ',');
String amountLabel(double? amount, double? max, String unit) {
  if (amount == null) return 'По вкусу';
  final range = max == null || (max - amount).abs() < 1e-8
      ? quantity(amount)
      : '${quantity(amount)}–${quantity(max)}';
  return unit.isEmpty ? range : '$range $unit';
}

class Ingredient {
  final String id, name, unit;
  final double? amount, amountMax;
  final String? quantityText, photoId;
  const Ingredient(
    this.id,
    this.name,
    this.amount,
    this.unit, {
    this.amountMax,
    this.quantityText,
    this.photoId,
  });
  factory Ingredient.fromJson(Map<String, dynamic> j) => Ingredient(
    j['id'] as String,
    j['name'] as String,
    (j['amount'] as num?)?.toDouble(),
    j['unit'] as String? ?? '',
    amountMax: (j['amountMax'] as num?)?.toDouble(),
    quantityText: j['quantityText'] as String?,
    photoId: j['photoId'] as String?,
  );
  String get art => photoId ?? id;
}

class StepPhoto {
  const StepPhoto(this.asset, this.caption);

  final String asset, caption;
}

class Method {
  final String id, title;
  final int? servings, minutes, minutesMax;
  final List<String> equipment, extraEquipment, steps;
  final String? mode, model, servingsText, minutesText, safetyNote;
  final num? temperature, temperatureMax;
  final List<Ingredient> ingredients;
  final Map<int, StepPhoto> stepPhotos;
  final bool needsReview, detailedSteps, servingsBaselineAdded;
  Method.fromJson(Map<String, dynamic> j)
    : id = j['id'],
      title = j['title'],
      servings = (j['servings'] as num?)?.toInt(),
      minutes = (j['minutes'] as num?)?.toInt(),
      minutesMax = (j['minutesMax'] as num?)?.toInt(),
      servingsText = j['servingsText'],
      minutesText = j['minutesText'],
      equipment = List<String>.from(j['equipment']),
      extraEquipment = List<String>.from(
        j['extraEquipment'] as List? ?? const [],
      ),
      steps = List<String>.from(j['steps']),
      stepPhotos = Map.unmodifiable(<int, StepPhoto>{
        for (final photo in j['stepPhotos'] as List? ?? const [])
          (photo['step'] as int): StepPhoto(photo['asset'], photo['caption']),
      }),

      mode = j['mode'],
      model = j['model'],
      safetyNote = j['safetyNote'],
      needsReview = j['needsReview'] == true,
      detailedSteps = j['detailedSteps'] == true,
      servingsBaselineAdded = j['servingsBaselineAdded'] == true,
      temperature = j['temperature'],
      temperatureMax = j['temperatureMax'],
      ingredients = (j['ingredients'] as List)
          .map((e) => Ingredient.fromJson(e as Map<String, dynamic>))
          .toList();
  bool get canScale => servings != null && servings! > 0;
  bool usesOnly(String appliance) =>
      equipment.length == 1 &&
      equipment.single == appliance &&
      extraEquipment.isEmpty;
  bool within(int maximum) => (minutesMax ?? minutes ?? 999999) <= maximum;
  String? get timing =>
      minutesText ??
      (minutes == null
          ? null
          : minutesMax == null || minutesMax == minutes
          ? '$minutes мин'
          : '$minutes–$minutesMax мин');
  double factor(int people) => canScale ? people / servings! : 1;
  double? scaled(Ingredient i, int people) =>
      i.amount == null ? null : i.amount! * factor(people);
  double? scaledMax(Ingredient i, int people) =>
      i.amountMax == null ? null : i.amountMax! * factor(people);
  String amountFor(Ingredient i, int people) =>
      i.quantityText?.isNotEmpty == true
      ? i.quantityText!
      : amountLabel(scaled(i, people), scaledMax(i, people), i.unit);
}

class Recipe {
  final String id, title, category;
  final String? pasta, sourceUrl, description, meal, photoId;
  final List<String> mealTags;
  final bool pp;
  final Map<String, num>? nutrition;
  final List<Method> versions;
  Recipe.fromJson(Map<String, dynamic> j)
    : id = j['id'],
      title = j['title'],
      category = j['category'],
      pasta = j['pasta'],
      sourceUrl = j['sourceUrl'],
      description = j['description'],
      photoId = j['photoId'],
      meal = j['meal'],
      mealTags = List<String>.from(j['mealTags'] as List? ?? const []),
      pp = j['pp'] == true || j['nutrition'] != null,
      nutrition = (j['nutrition'] as Map?)?.cast<String, num>(),
      versions = (j['versions'] as List)
          .map((e) => Method.fromJson(e as Map<String, dynamic>))
          .toList();
  String get art => photoId ?? id;
  bool servesAt(String slot) {
    if (meal != null || mealTags.isNotEmpty) {
      return meal == slot || mealTags.contains(slot);
    }
    return switch (category) {
      'Завтраки' => slot == 'Завтрак',
      'Супы' => slot == 'Обед',
      _ => slot == 'Обед' || slot == 'Ужин',
    };
  }

  int get defaultMeal {
    final explicit = meals.indexOf(meal ?? '');
    if (explicit >= 0) return explicit;
    final inferred = meals.indexWhere(servesAt);
    return inferred < 0 ? 1 : inferred;
  }

  bool matchesText(String query, Method method) {
    final haystack = normalize(
      [title, pasta ?? '', ...method.ingredients.map((i) => i.name)].join(' '),
    );
    return normalize(query).split(RegExp(r'\s+')).every(haystack.contains);
  }

  static List<Recipe> decode(String source) => (jsonDecode(source) as List)
      .map((x) => Recipe.fromJson(x as Map<String, dynamic>))
      .toList();
}

class Entry {
  final String recipeId, methodId;
  final int servings;
  // Null denotes an entry stored before explicit portion tracking existed.
  final bool? servingsChosen;
  const Entry(
    this.recipeId,
    this.methodId,
    this.servings, {
    this.servingsChosen,
  });
  int portionsFor(Method method) =>
      method.canScale &&
          (servingsChosen == false ||
              (servingsChosen == null &&
                  servings == 1 &&
                  method.servingsBaselineAdded))
      ? method.servings!
      : servings;
  Entry.fromJson(Map j)
    : recipeId = j['recipe'],
      methodId = j['method'],
      servings = j['servings'],
      servingsChosen = j['servingsChosen'];
  Map<String, dynamic> toJson() => {
    'recipe': recipeId,
    'method': methodId,
    'servings': servings,
    if (servingsChosen != null) 'servingsChosen': servingsChosen,
  };
}

class ShoppingLine {
  final String key, name, unit;
  final double? amount, amountMax;
  final String? quantityText, photoId;
  const ShoppingLine(
    this.key,
    this.name,
    this.unit,
    this.amount, {
    this.amountMax,
    this.quantityText,
    this.photoId,
  });
  String get detail => quantityText ?? amountLabel(amount, amountMax, unit);
  double get requiredAmount => amountMax ?? amount ?? 0;
}

const shoppingUnits = ['', 'г', 'кг', 'мл', 'л', 'шт', 'упак.', 'пучок'];

bool isCookingStaple(ShoppingLine line) {
  if (line.key.startsWith('manual:')) return false;
  final name = normalize(line.name), detail = normalize(line.detail);
  final known = RegExp(
    r'^(?:соль(?: |$)|морская соль|перец (?:черный|красный|молотый|душистый)|черный перец|молотый перец|лавровый лист|специ[ия]|приправ[аы]|паприка|корица|мускатный орех|сушеные травы)',
  ).hasMatch(name);
  if (!known) return false;
  return detail.contains('щепот') ||
      detail.contains('по вкусу') ||
      detail.contains('по желанию') ||
      detail.contains('на кончике ножа') ||
      line.amount == null ||
      (line.unit == 'г' && line.requiredAmount <= 5) ||
      (line.unit.startsWith('ч.') && line.requiredAmount <= 1) ||
      (name.startsWith('лавровый лист') &&
          line.unit == 'шт' &&
          line.requiredAmount <= 2);
}

bool _validPurchaseAmount(double? n) =>
    n == null || (n.isFinite && n > 0 && n <= 100000);
bool _validPurchaseName(String n) => n.trim().isNotEmpty && n.length <= 100;

class ManualPurchase {
  const ManualPurchase(this.id, this.name, this.amount, this.unit);
  final String id, name, unit;
  final double? amount;
  ShoppingLine get line => ShoppingLine(
    'manual:$id',
    name,
    amount == null ? '' : unit,
    amount,
    quantityText: amount == null ? 'Количество не указано' : null,
  );
  factory ManualPurchase.fromJson(Map j) {
    final row = ManualPurchase(
      j['id'] as String,
      j['name'] as String,
      (j['amount'] as num?)?.toDouble(),
      j['unit'] as String,
    );
    if (!RegExp(r'^[0-9-]{1,35}$').hasMatch(row.id) ||
        !_validPurchaseName(row.name) ||
        !_validPurchaseAmount(row.amount) ||
        !shoppingUnits.contains(row.unit)) {
      throw const FormatException();
    }
    return row;
  }
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'amount': amount,
    'unit': unit,
  };
}

class ShoppingAdjustment {
  const ShoppingAdjustment(this.baseline, {this.amount, this.hidden = false});
  final String baseline;
  final double? amount;
  final bool hidden;
  factory ShoppingAdjustment.fromJson(Map j) {
    final row = ShoppingAdjustment(
      j['baseline'] as String,
      amount: (j['amount'] as num?)?.toDouble(),
      hidden: j['hidden'] == true,
    );
    if (row.baseline.isEmpty ||
        row.baseline.length > 800 ||
        !_validPurchaseAmount(row.amount) ||
        (!row.hidden && row.amount == null)) {
      throw const FormatException();
    }
    return row;
  }
  Map<String, Object?> toJson() => {
    'baseline': baseline,
    'amount': amount,
    'hidden': hidden,
  };
}

List<ShoppingLine> combine(Iterable<(Method, int)> meals) {
  final result = <String, ShoppingLine>{};
  for (final (method, servings) in meals) {
    for (final i in method.ingredients) {
      final value = method.scaled(i, servings);
      final multiplier = i.unit == 'кг' || i.unit == 'л' ? 1000 : 1;
      final unit = value == null
          ? ''
          : switch (i.unit) {
              'кг' => 'г',
              'л' => 'мл',
              _ => i.unit,
            };
      final text = i.quantityText?.trim();
      final qualifier = text == null || text.isEmpty ? '' : '|$text';
      final key = '${i.id}|${value == null ? "taste" : unit}$qualifier';
      final scaled = value == null ? null : value * multiplier;
      final prev = result[key];
      final sum = scaled == null ? null : (prev?.amount ?? 0) + scaled;
      final max = method.scaledMax(i, servings);
      final high = scaled == null
          ? null
          : (prev?.amountMax ?? prev?.amount ?? 0) +
                (max == null ? scaled : max * multiplier);
      result[key] = ShoppingLine(
        key,
        i.name,
        unit,
        sum,
        amountMax: high,
        quantityText: text?.isEmpty == true ? null : text,
        photoId: i.art,
      );
    }
  }
  return result.values.toList()
    ..sort((a, b) => normalize(a.name).compareTo(normalize(b.name)));
}

List<(Recipe, List<Method>)> dinnerIdeas(
  Planner planner,
  DateTime date, {
  int limit = 3,
}) {
  final candidates = <(Recipe, List<Method>)>[];
  for (final recipe in planner.recipes) {
    if (!recipe.servesAt('Ужин')) continue;
    final methods = recipe.versions
        .where(
          (m) =>
              !m.needsReview &&
              (planner.equipment.isEmpty ||
                  (planner.equipment.containsAll(m.equipment) &&
                      m.extraEquipment.isEmpty)),
        )
        .toList();
    if (methods.isNotEmpty) candidates.add((recipe, methods));
  }
  if (candidates.isEmpty) return const [];
  candidates.sort((a, b) => a.$1.id.compareTo(b.$1.id));
  final n = candidates.length;
  final take = limit.clamp(0, n);
  final ordinal = DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(2020)).inDays;
  final start = (ordinal * (take < n ? take : 1)) % n;
  return [for (var i = 0; i < take; i++) candidates[(start + i) % n]];
}

const plannerStateKey = 'week-kitchen-v1';
const plannerRecoveryKey = 'week-kitchen-recovery-v1';
const plannerBackupLimit = 1024 * 1024;

class PlannerSnapshot {
  final Set<String> equipment;
  final Map<String, Entry> entries;
  final Map<String, Map<String, double>> checks;
  final Map<String, Map<String, Entry>> cart;
  final Map<String, List<ManualPurchase>> manual;
  final Map<String, Map<String, ShoppingAdjustment>> adjustments;
  PlannerSnapshot._(
    this.equipment,
    this.entries,
    this.checks, [
    this.cart = const {},
    this.manual = const {},
    this.adjustments = const {},
  ]);

  factory PlannerSnapshot.parse(String raw, {bool file = false}) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      if (file && (j['format'] != 'stasya-planner' || j['version'] != 1)) {
        throw const FormatException('Не та версия резервной копии.');
      }
      final equipment = Set<String>.from(j['equipment'] as List);
      final entries = <String, Entry>{};
      for (final e in (j['entries'] as Map<String, dynamic>).entries) {
        final parts = e.key.split('/');
        final value = Entry.fromJson(e.value as Map);
        if (parts.length != 2 ||
            !_validDate(parts.first) ||
            !const ['0', '1', '2'].contains(parts.last) ||
            value.servings < 1 ||
            value.servings > 10000 ||
            value.recipeId.isEmpty ||
            value.methodId.isEmpty) {
          throw const FormatException();
        }
        entries[e.key] = value;
      }
      final checks = <String, Map<String, double>>{};
      for (final e in (j['checks'] as Map<String, dynamic>).entries) {
        if (!(e.key.startsWith('d:') || e.key.startsWith('w:')) ||
            !_validDate(e.key.substring(2))) {
          throw const FormatException();
        }
        checks[e.key] = (e.value as Map<String, dynamic>).map((k, v) {
          final amount = (v as num).toDouble();
          if (!amount.isFinite || amount < 0) throw const FormatException();
          return MapEntry(k, amount);
        });
      }
      final cart = <String, Map<String, Entry>>{};
      for (final day in (j['cart'] as Map<String, dynamic>? ?? {}).entries) {
        if (!_validDate(day.key)) throw const FormatException();
        cart[day.key] = {};
        for (final row in (day.value as List)) {
          final entry = Entry.fromJson(row as Map);
          if (entry.recipeId.isEmpty ||
              entry.methodId.isEmpty ||
              entry.servings < 1 ||
              entry.servings > 10000) {
            throw const FormatException();
          }
          cart[day.key]![Planner.cartKey(entry)] = entry;
        }
      }
      final manual = <String, List<ManualPurchase>>{};
      for (final e in (j['manual'] as Map<String, dynamic>? ?? {}).entries) {
        if (!_validDate(e.key)) throw const FormatException();
        manual[e.key] = (e.value as List)
            .map((x) => ManualPurchase.fromJson(x as Map))
            .toList();
      }
      final adjustments = <String, Map<String, ShoppingAdjustment>>{};
      for (final e
          in (j['adjustments'] as Map<String, dynamic>? ?? {}).entries) {
        if (!(e.key.startsWith('d:') || e.key.startsWith('w:')) ||
            !_validDate(e.key.substring(2))) {
          throw const FormatException();
        }
        adjustments[e.key] = (e.value as Map<String, dynamic>).map(
          (k, v) => MapEntry(k, ShoppingAdjustment.fromJson(v as Map)),
        );
      }
      return PlannerSnapshot._(
        equipment,
        entries,
        checks,
        cart,
        manual,
        adjustments,
      );
    } on Object {
      throw const FormatException(
        'Файл резервной копии повреждён или не подходит.',
      );
    }
  }

  static bool _validDate(String key) {
    final parsed = DateTime.tryParse(key);
    return parsed != null &&
        parsed.year >= 1000 &&
        parsed.year <= 9999 &&
        key == dateKey(parsed);
  }
}

enum CartResult { saved, unchanged, planned, unavailable }

class Planner extends ChangeNotifier {
  final SharedPreferences prefs;
  final List<Recipe> recipes;
  late final Map<String, Recipe> byId = {
    for (final recipe in recipes) recipe.id: recipe,
  };
  final equipment = <String>{};
  final entries = <String, Entry>{};
  final _cart = <String, Map<String, Entry>>{};
  final _checks = <String, Map<String, double>>{};
  final _manual = <String, List<ManualPurchase>>{};
  final _adjustments = <String, Map<String, ShoppingAdjustment>>{};
  int _manualSequence = 0;
  bool saveError = false;
  bool loadError = false;
  bool recoveredFromBackup = false;
  String? _lastSaved;
  Future<void> _pending = Future<void>.value();

  Planner(this.prefs, this.recipes) {
    try {
      final raw = prefs.getString(plannerStateKey);
      if (raw != null) {
        _load(PlannerSnapshot.parse(raw));
        _lastSaved = raw;
        return;
      }
      if (!prefs.containsKey(plannerRecoveryKey)) return;
    } on Object {
      // Keep the original value untouched until a valid copy or explicit reset.
    }
    try {
      final backup = prefs.getString(plannerRecoveryKey);
      if (backup != null) {
        _load(PlannerSnapshot.parse(backup));
        _lastSaved = backup;
        recoveredFromBackup = true;
        return;
      }
    } on Object {
      // A broken recovery copy isn't a reason to overwrite the original.
    }
    loadError = true;
  }

  void _load(PlannerSnapshot snapshot) {
    equipment
      ..clear()
      ..addAll(snapshot.equipment.where(appliances.containsKey));
    entries
      ..clear()
      ..addAll(snapshot.entries);
    _checks
      ..clear()
      ..addAll(snapshot.checks.map((k, v) => MapEntry(k, Map.of(v))));
    _cart
      ..clear()
      ..addAll(snapshot.cart.map((k, v) => MapEntry(k, Map.of(v))));
    _manual
      ..clear()
      ..addAll(snapshot.manual.map((k, v) => MapEntry(k, List.of(v))));
    _adjustments
      ..clear()
      ..addAll(snapshot.adjustments.map((k, v) => MapEntry(k, Map.of(v))));
    _reconcile();
  }

  static String cartKey(Entry e) => jsonEncode([e.recipeId, e.methodId]);

  int _alreadyPlanned(String date, Entry e, Method m) {
    var total = 0;
    for (final row in entries.entries) {
      final planned = row.value;
      if (row.key.startsWith('$date/') &&
          planned.recipeId == e.recipeId &&
          planned.methodId == e.methodId) {
        total += m.canScale ? planned.portionsFor(m) : 1;
      }
    }
    return total;
  }

  List<({DateTime date, Entry entry})> cartEntries(DateTime day, bool week) {
    final start = week ? monday(day) : day;
    return [
      for (var i = 0; i < (week ? 7 : 1); i++)
        for (final entry in (_cart[dateKey(plusDays(start, i))] ?? {}).values)
          (date: plusDays(start, i), entry: entry),
    ];
  }

  // The cart is independent of planning. Repeated commands set, not add,
  // the amount for this recipe, method and day.
  Future<CartResult> addToCart(DateTime day, Entry e) async {
    final m = methodFor(e);
    if (loadError ||
        m == null ||
        e.servings < 1 ||
        e.servings > 10000 ||
        m.ingredients.isEmpty) {
      return CartResult.unavailable;
    }
    final date = dateKey(day);
    final rows = _cart[date];
    final old = rows?[cartKey(e)];
    if (old == null &&
        _alreadyPlanned(date, e, m) >= (m.canScale ? e.portionsFor(m) : 1)) {
      return CartResult.planned;
    }
    if (old?.servings == e.servings && !saveError) return CartResult.unchanged;
    (_cart[date] ??= {})[cartKey(e)] = e;
    _reconcile();
    _save();
    await persisted;
    return saveError ? CartResult.unavailable : CartResult.saved;
  }

  void removeFromCart(DateTime day, Entry e) {
    if (loadError) return;
    final date = dateKey(day), rows = _cart[date];
    if (rows?.remove(cartKey(e)) == null) return;
    if (rows!.isEmpty) _cart.remove(date);
    _reconcile();
    _save();
  }

  Future<bool> clearShoppingCart(DateTime day, bool week) async {
    if (loadError) return false;
    for (final date in _shoppingDates(scope(day, week))) {
      _cart.remove(date);
      _manual.remove(date);
    }
    _reconcile();
    _save();
    await persisted;
    return !saveError;
  }

  Method? methodFor(Entry e) {
    for (final m in byId[e.recipeId]?.versions ?? <Method>[]) {
      if (m.id == e.methodId && !m.needsReview) return m;
    }
    return null;
  }

  Entry? entry(DateTime day, int meal) => entries['${dateKey(day)}/$meal'];
  void saveEntry(DateTime day, int meal, Entry? value) {
    if (loadError) return;
    final key = '${dateKey(day)}/$meal';
    if (value == null) {
      entries.remove(key);
    } else {
      entries[key] = value;
    }
    _reconcile();
    _save();
  }

  VoidCallback? removeWithUndo(DateTime day, int meal) {
    final old = entry(day, meal);
    if (old == null || loadError) return null;
    final saved = {
      for (final week in [false, true])
        scope(day, week): Map<String, double>.of(
          _checks[scope(day, week)] ?? {},
        ),
    };
    saveEntry(day, meal, null);
    var used = false;
    return () {
      if (used || loadError || entry(day, meal) != null) return;
      used = true;
      entries['${dateKey(day)}/$meal'] = old;
      _reconcile();
      for (final scope in saved.entries) {
        for (final line in _shopping(scope.key)) {
          final amount = scope.value[line.key];
          if (amount != null && line.requiredAmount <= amount + 1e-8) {
            _checks.putIfAbsent(scope.key, () => {})[line.key] =
                line.requiredAmount;
          }
        }
      }
      _save();
    };
  }

  void setEquipment(Set<String> selected) {
    if (loadError) return;
    equipment
      ..clear()
      ..addAll(selected);
    _save();
  }

  String scope(DateTime day, bool week) =>
      '${week ? "w" : "d"}:${dateKey(week ? monday(day) : day)}';
  List<ShoppingLine> shopping(DateTime day, bool week) =>
      _shopping(scope(day, week));
  List<ShoppingLine> cookingStaples(DateTime day, bool week) =>
      _ingredients(scope(day, week)).where(isCookingStaple).toList();

  String _original(ShoppingLine l) =>
      jsonEncode([l.unit, l.amount, l.amountMax, l.quantityText]);

  List<ShoppingLine> hiddenShopping(DateTime day, bool week) {
    final key = scope(day, week);
    return _ingredients(key).where((line) {
      final a = _adjustments[key]?[line.key];
      return a?.hidden == true && a!.baseline == _original(line);
    }).toList();
  }

  bool adjustedShopping(DateTime day, bool week, ShoppingLine line) =>
      _adjustments[scope(day, week)]?[line.key]?.amount != null;

  void setShoppingAdjustment(
    DateTime day,
    bool week,
    ShoppingLine line, {
    double? amount,
    bool hide = false,
  }) {
    if (loadError ||
        !_validPurchaseAmount(amount) ||
        line.key.startsWith('manual:')) {
      return;
    }
    final key = scope(day, week);
    final original = _ingredients(
      key,
    ).where((item) => item.key == line.key).firstOrNull;
    if (original == null ||
        (!hide && (amount == null || original.unit.isEmpty))) {
      return;
    }
    (_adjustments[key] ??= {})[line.key] = ShoppingAdjustment(
      _original(original),
      amount: amount,
      hidden: hide,
    );
    _reconcile();
    _save();
  }

  void restoreShoppingAdjustment(DateTime day, bool week, ShoppingLine line) {
    if (loadError || _adjustments[scope(day, week)]?.remove(line.key) == null) {
      return;
    }
    _reconcile();
    _save();
  }

  String? _manualDay(String key) {
    if (!key.startsWith('manual:')) return null;
    final id = key.substring(7);
    for (final e in _manual.entries) {
      if (e.value.any((line) => line.id == id)) return e.key;
    }
    return null;
  }

  bool saveManualPurchase(
    DateTime day,
    String name,
    double? amount,
    String unit, {
    String? key,
  }) {
    if (loadError ||
        !_validPurchaseName(name) ||
        !_validPurchaseAmount(amount) ||
        !shoppingUnits.contains(unit)) {
      return false;
    }
    final date = key == null ? dateKey(day) : _manualDay(key);
    if (date == null) return false;
    final id =
        key?.substring(7) ??
        ('${DateTime.now().microsecondsSinceEpoch}-${_manualSequence++}');
    final list = _manual.putIfAbsent(date, () => []);
    final index = list.indexWhere((l) => l.id == id);
    final value = ManualPurchase(
      id,
      name.trim(),
      amount,
      amount == null ? '' : unit,
    );
    if (index < 0) {
      list.add(value);
    } else {
      if (normalize(list[index].name) != normalize(value.name) ||
          list[index].unit != value.unit) {
        for (final checked in _checks.values) {
          checked.remove(value.line.key);
        }
      }
      list[index] = value;
    }
    _reconcile();
    _save();
    return true;
  }

  void removeManualPurchase(ShoppingLine line) {
    if (loadError) return;
    final date = _manualDay(line.key);
    if (date == null) return;
    final list = _manual[date]!;
    list.removeWhere((item) => item.line.key == line.key);
    if (list.isEmpty) _manual.remove(date);
    _reconcile();
    _save();
  }

  List<ShoppingLine> _shopping(String scopeKey) {
    final edits = _adjustments[scopeKey];
    final result = <ShoppingLine>[];
    for (final line in _ingredients(scopeKey)) {
      if (isCookingStaple(line)) continue;
      final edit = edits?[line.key];
      if (edit == null || edit.baseline != _original(line)) {
        result.add(line);
      } else if (!edit.hidden) {
        result.add(
          ShoppingLine(
            line.key,
            line.name,
            line.unit,
            edit.amount,
            photoId: line.photoId,
          ),
        );
      }
    }
    for (final date in _shoppingDates(scopeKey)) {
      result.addAll((_manual[date] ?? []).map((row) => row.line));
    }
    return result
      ..sort((a, b) => normalize(a.name).compareTo(normalize(b.name)));
  }

  Set<String> _shoppingDates(String scopeKey) {
    final day = DateTime.parse(scopeKey.substring(2));
    return {
      for (var i = 0; i < (scopeKey.startsWith('w') ? 7 : 1); i++)
        dateKey(plusDays(day, i)),
    };
  }

  List<ShoppingLine> _ingredients(String scopeKey) {
    final dates = _shoppingDates(scopeKey);
    return combine([
      for (final e in entries.entries)
        if (dates.contains(e.key.split("/").first))
          if (methodFor(e.value) case final Method m)
            (m, e.value.portionsFor(m)),
      for (final date in dates)
        for (final e in (_cart[date] ?? {}).values)
          if (methodFor(e) case final Method m)
            if ((m.canScale ? e.portionsFor(m) : 1) -
                    _alreadyPlanned(date, e, m)
                case final int remaining when remaining > 0)
              (m, remaining),
    ]);
  }

  bool checked(DateTime day, bool week, ShoppingLine l) =>
      _checks[scope(day, week)]?.containsKey(l.key) ?? false;
  void check(DateTime day, bool week, ShoppingLine l, bool on) {
    if (loadError) return;
    final list = _checks.putIfAbsent(scope(day, week), () => {});
    if (on) {
      list[l.key] = l.requiredAmount;
    } else {
      list.remove(l.key);
    }
    _save();
  }

  void _reconcile() {
    for (final e in _adjustments.entries) {
      final current = {
        for (final l in _ingredients(e.key)) l.key: _original(l),
      };
      e.value.removeWhere((key, edit) => current[key] != edit.baseline);
    }
    _adjustments.removeWhere((_, items) => items.isEmpty);
    for (final e in _checks.entries) {
      final current = {
        for (final l in _shopping(e.key)) l.key: l.requiredAmount,
      };
      e.value.removeWhere(
        (k, old) => !current.containsKey(k) || current[k]! > old + 1e-8,
      );
      e.value.updateAll((k, _) => current[k]!);
    }
    _checks.removeWhere((_, items) => items.isEmpty);
  }

  Map<String, Object> _state() => {
    'equipment': equipment.toList(),
    'entries': entries,
    'checks': _checks,
    'cart': _cart.map((k, v) => MapEntry(k, v.values.toList())),
    'manual': _manual,
    'adjustments': _adjustments,
  };

  String exportBackup() => const JsonEncoder.withIndent(
    '  ',
  ).convert({'format': 'stasya-planner', 'version': 1, ..._state()});

  void restore(PlannerSnapshot validCopy) {
    _load(validCopy);
    loadError = false;
    recoveredFromBackup = false;
    _save();
  }

  void resetUnreadable() {
    if (!loadError) return;
    restore(PlannerSnapshot._({}, {}, {}));
  }

  Future<void> get persisted => _pending;
  void _save() {
    final json = jsonEncode(_state());
    _pending = _pending.then((_) async {
      final oldError = saveError;
      try {
        final last = _lastSaved;
        // Don't replace a good main copy unless a recovery copy is available.
        if (last != null &&
            last != json &&
            !await prefs.setString(plannerRecoveryKey, last)) {
          throw StateError('Unable to write the recovery copy.');
        }
        saveError = !await prefs.setString(plannerStateKey, json);
        if (!saveError) _lastSaved = json;
      } on Object {
        saveError = true;
      }
      if (oldError != saveError) notifyListeners();
    });
    notifyListeners();
  }
}
