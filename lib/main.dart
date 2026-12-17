// Material remains compatible with Flutter SDKs before the material_ui split.
// ignore_for_file: deprecated_member_use
import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'domain.dart';
import 'cook_mode.dart';
import 'shopping_edit.dart';
import 'food_art.dart';
import 'living_cover.dart';
import 'feedback.dart';
import 'contacts.dart';
import 'favorites.dart';
import 'kitchen_chat.dart';
import 'recipe_questions.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final catalog = Recipe.decode(
      await rootBundle.loadString('assets/recipes.json'),
    );
    final prefs = await SharedPreferences.getInstance();
    runApp(KitchenApp(planner: Planner(prefs, catalog)));
  } on Object {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text(
              'Не удалось открыть каталог или локальное хранилище. Перезапустите приложение.',
            ),
          ),
        ),
      ),
    );
  }
}

class KitchenApp extends StatelessWidget {
  final Planner planner;
  final bool animateCover;
  const KitchenApp({
    super.key,
    required this.planner,
    this.animateCover = true,
  });
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'Стася готовит',
    locale: const Locale('ru'),
    supportedLocales: const [Locale('ru')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: "KitchenRoboto",
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: amber,
            brightness: Brightness.dark,
          ).copyWith(
            primary: amber,
            onPrimary: const Color(0xff21180b),
            surface: surface,
            onSurface: ivory,
            onSurfaceVariant: muted,
            surfaceContainerHighest: raised,
            outline: stroke,
            outlineVariant: stroke,
            secondaryContainer: const Color(0xff493723),
            onSecondaryContainer: amber,
          ),
      scaffoldBackgroundColor: ink,
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(19),
          side: const BorderSide(color: stroke),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: surface,
        indicatorColor: Color(0xff443521),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: ink,
        foregroundColor: ivory,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    home: KitchenHome(planner: planner, animateCover: animateCover),
  );
}

class KitchenHome extends StatefulWidget {
  final Planner planner;
  final bool animateCover;
  const KitchenHome({
    super.key,
    required this.planner,
    this.animateCover = true,
  });
  @override
  State<KitchenHome> createState() => _KitchenHomeState();
}

enum _KitchenTab { menu, catalog, shopping, feedback }

class _KitchenHomeState extends State<KitchenHome> {
  _KitchenTab tab = _KitchenTab.menu;
  bool weekly = true;
  DateTime day = DateUtils.dateOnly(DateTime.now());
  Planner get p => widget.planner;
  late final Favorites favorites = Favorites(p.prefs);
  @override
  void dispose() {
    favorites.dispose();
    super.dispose();
  }

  bool fileBusy = false;
  final kitchenHistory = <KitchenTurn>[];
  final recipeHistories = <(String, String, int), List<KitchenTurn>>{};

  void feedback(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> backupAction(bool restore) async {
    if (fileBusy) return;
    setState(() => fileBusy = true);
    try {
      if (!restore) {
        final bytes = utf8.encode(p.exportBackup());
        if (bytes.length > plannerBackupLimit) {
          feedback('Меню слишком большое для резервной копии.');
          return;
        }
        final saved = await FilePicker.platform.saveFile(
          dialogTitle: 'Сохранить резервную копию',
          fileName: 'stasya-menu-${dateKey(DateTime.now())}.json',
          bytes: bytes,
        );
        if (saved != null) feedback('Резервная копия сохранена.');
        return;
      }
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
        withData: false,
        withReadStream: true,
      );
      if (picked == null || !mounted) return;
      if (picked.files.single.size > plannerBackupLimit) {
        feedback('Файл слишком большой для резервной копии меню.');
        return;
      }
      final stream = picked.files.single.readStream;
      final data = BytesBuilder(copy: false);
      if (stream == null) {
        data.add(await picked.xFiles.single.readAsBytes());
      } else {
        await for (final chunk in stream) {
          if (data.length + chunk.length > plannerBackupLimit) {
            feedback('Файл слишком большой для резервной копии меню.');
            return;
          }
          data.add(chunk);
        }
      }
      final snapshot = PlannerSnapshot.parse(
        utf8.decode(data.takeBytes()),
        file: true,
      );
      if (!mounted) return;
      if (!await confirm(
            'Восстановить меню?',
            'Блюд в копии: ${snapshot.entries.length}. Текущее меню, техника и отметки покупок будут заменены.',
            'Восстановить',
          ) ||
          !mounted) {
        return;
      }
      p.restore(snapshot);
      await p.persisted;
      feedback(
        p.saveError
            ? 'Не удалось сохранить восстановленное меню.'
            : 'Меню восстановлено.',
      );
    } on FormatException {
      feedback('Файл повреждён или не является резервной копией меню.');
    } on Object {
      feedback(
        restore
            ? 'Не удалось открыть резервную копию.'
            : 'Не удалось сохранить резервную копию.',
      );
    } finally {
      if (mounted) setState(() => fileBusy = false);
    }
  }

  Future<bool> confirm(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  Future<void> resetUnreadable() async {
    if (!await confirm(
          'Начать с пустого меню?',
          'Повреждённое меню будет заменено пустым. Если у вас есть копия, лучше восстановить её.',
          'Начать заново',
        ) ||
        !mounted) {
      return;
    }
    p.resetUnreadable();
  }

  void removeMeal(int slot) {
    final undo = p.removeWithUndo(day, slot);
    if (undo == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Блюдо удалено из меню'),
          action: SnackBarAction(label: 'Отменить', onPressed: undo),
        ),
      );
  }

  Future<void> settings() async {
    if (p.loadError) {
      feedback('Сначала восстановите сохранённые данные.');
      return;
    }
    final selected = Set<String>.of(p.equipment);
    final answer = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Моя техника'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Отметьте приборы дома. В каталоге можно показать только подходящие способы.',
                ),
                const SizedBox(height: 8),
                for (final item in appliances.entries)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(item.value),
                    value: selected.contains(item.key),
                    onChanged: (on) => update(() {
                      if (on == true) {
                        selected.add(item.key);
                      } else {
                        selected.remove(item.key);
                      }
                    }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, selected),
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (answer != null) p.setEquipment(answer);
  }

  Future<void> changeDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: day,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => day = picked);
  }

  Future<void> openRecipe(
    Recipe recipe,
    List<Method> versions, {
    int? slot,
    Entry? original,
  }) async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final savedDay = day;
    final result = await Navigator.of(context).push<Draft>(
      MaterialPageRoute(
        builder: (_) => RecipePage(
          recipe: recipe,
          versions: versions,
          initialDay: savedDay,
          slot: slot,
          original: original,
          favorites: favorites,
          onAsk: (question) => openKitchenConversation(question: question),
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (p.loadError) {
      feedback('Сначала восстановите меню из копии в настройках.');
      return;
    }
    final occupied = p.entry(result.day, result.meal);
    if (occupied != null && original == null) {
      final previous = p.byId[occupied.recipeId]?.title;
      final when = '${shortDate(result.day)} · ${meals[result.meal]}';
      final ok = await confirm(
        'Заменить блюдо?',
        previous == null
            ? '$when: добавить «${recipe.title}» вместо текущего блюда?'
            : '$when: заменить «$previous» на «${recipe.title}»? Список покупок пересчитается.',
        'Заменить',
      );
      if (!ok || !mounted) return;
    }
    p.saveEntry(result.day, result.meal, result.entry);
    setState(() => day = result.day);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${recipe.title} · ${shortDate(result.day)} · ${meals[result.meal].toLowerCase()}',
        ),
        action: SnackBarAction(
          label: 'Меню',
          onPressed: () => setState(() => tab = _KitchenTab.menu),
        ),
      ),
    );
  }

  Future<void> pickForSlot(int slot) async {
    if (p.loadError) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final picked = await Navigator.of(context).push<(Recipe, List<Method>)>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text('${meals[slot]} · ${shortDate(day)}')),
          body: Frame(
            child: Catalog(
              planner: p,
              initialMeal: meals[slot],
              favorites: favorites,
              onConfigureEquipment: settings,
              onPick: (recipe, methods) =>
                  Navigator.pop(context, (recipe, methods)),
            ),
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      await openRecipe(picked.$1, picked.$2, slot: slot);
    }
  }

  Widget homeSettingsButton() => PopupMenuButton<String>(
    tooltip: 'Настройки и резервные копии',
    icon: const Icon(Icons.more_horiz),
    onSelected: (action) {
      switch (action) {
        case 'assistant':
          openKitchenConversation();
        case 'equipment':
          settings();
        case 'export':
          backupAction(false);
        case 'import':
          backupAction(true);
        case 'reset':
          resetUnreadable();
      }
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'assistant', child: Text('Кухонный помощник')),
      PopupMenuItem(
        value: 'equipment',
        enabled: !p.loadError,
        child: const Text('Моя техника'),
      ),
      PopupMenuItem(
        value: 'export',
        enabled: !fileBusy && !p.loadError,
        child: const Text('Сохранить копию меню'),
      ),
      PopupMenuItem(
        value: 'import',
        enabled: !fileBusy,
        child: const Text('Восстановить из файла'),
      ),
      if (p.loadError)
        const PopupMenuItem(value: 'reset', child: Text('Начать заново')),
    ],
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([p, favorites]),
    builder: (context, _) => Scaffold(
      appBar: tab == _KitchenTab.menu
          ? null
          : AppBar(
              centerTitle: false,
              title: const Text(
                'Стася готовит',
                style: TextStyle(fontWeight: FontWeight.w900),
              ),
              actions: [homeSettingsButton()],
            ),
      body: SafeArea(
        top: tab == _KitchenTab.menu,
        bottom: false,
        child: Column(
          children: [
            if (p.loadError)
              ListTile(
                leading: const Icon(Icons.warning_amber, color: amber),
                title: const Text('Не удалось прочитать сохранённое меню'),
                subtitle: const Text(
                  'Данные не перезаписаны. Восстановите меню из копии.',
                ),
                trailing: TextButton(
                  onPressed: fileBusy ? null : () => backupAction(true),
                  child: const Text('Открыть файл'),
                ),
              )
            else if (p.recoveredFromBackup)
              const ListTile(
                leading: Icon(Icons.history, color: amber),
                title: Text('Открыта предыдущая сохранённая копия'),
                subtitle: Text('Самые свежие изменения могли не сохраниться.'),
              ),
            if (p.saveError)
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Не удалось сохранить данные на устройстве.'),
              ),
            Expanded(
              child: Frame(
                child: IndexedStack(
                  index: tab.index,
                  children: [
                    menu(),
                    Catalog(
                      planner: p,
                      onPick: openRecipe,
                      favorites: favorites,
                      onConfigureEquipment: settings,
                    ),
                    shopping(),
                    FeedbackPage(
                      prefs: p.prefs,
                      onContacts: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(builder: (_) => const ContactsPage()),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: tab == _KitchenTab.menu
            ? const Color(0xff151812)
            : null,
        selectedIndex: tab.index,
        onDestinationSelected: (i) =>
            setState(() => tab = _KitchenTab.values[i]),
        destinations: const [
          NavigationDestination(
            key: ValueKey('nav-menu'),
            icon: Icon(Icons.calendar_today_outlined),
            label: 'Меню',
          ),
          NavigationDestination(
            key: ValueKey('nav-catalog'),
            icon: Icon(Icons.restaurant_menu),
            label: 'Каталог',
          ),
          NavigationDestination(
            icon: Icon(Icons.shopping_basket_outlined),
            label: 'Покупки',
          ),
          NavigationDestination(
            key: ValueKey('nav-feedback'),
            icon: Icon(Icons.feedback_outlined),
            label: 'Связь',
          ),
        ],
      ),
    ),
  );

  Widget dayBar() => Row(
    children: [
      IconButton(
        tooltip: 'Предыдущий день',
        onPressed: () => setState(() => day = plusDays(day, -1)),
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: OutlinedButton.icon(
          onPressed: changeDay,
          icon: const Icon(Icons.event),
          label: Text(
            '${weekdays[day.weekday - 1]}, ${shortDate(day)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      IconButton(
        tooltip: 'Следующий день',
        onPressed: () => setState(() => day = plusDays(day, 1)),
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );

  Future<void> openKitchenConversation({
    String? seed,
    RecipeQuestionContext? question,
  }) async {
    final selected = day;
    final history = question == null ? kitchenHistory : historyFor(question);
    final action = await Navigator.of(context).push<KitchenChatAction>(
      MaterialPageRoute(
        builder: (_) => KitchenChatPage(
          planner: p,
          selectedDay: selected,
          history: history,
          seed: seed,
          question: question,
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case ViewKitchenDish(:final recipe, :final methods):
        await openRecipe(recipe, methods);
      case ViewKitchenShopping(:final day, :final week):
        Navigator.of(context).popUntil((route) => route.isFirst);
        setState(() {
          this.day = day;
          weekly = week;
          tab = _KitchenTab.shopping;
        });
      case null:
        return;
    }
  }

  List<KitchenTurn> historyFor(RecipeQuestionContext question) {
    final key = (question.recipe.id, question.method.id, question.portions);
    if (!recipeHistories.containsKey(key) && recipeHistories.length >= 12) {
      recipeHistories.remove(recipeHistories.keys.first);
    }
    return recipeHistories.putIfAbsent(key, () => []);
  }

  Future<void> startPlanning() async {
    if (p.loadError) return;
    final slot = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Text(
                  'На какой приём пищи?',
                  style: Theme.of(sheet).textTheme.titleLarge,
                ),
              ),
              for (var index = 0; index < meals.length; index++)
                ListTile(
                  key: ValueKey('start-meal-$index'),
                  leading: Icon(
                    const [
                      Icons.free_breakfast_outlined,
                      Icons.soup_kitchen_outlined,
                      Icons.dinner_dining_outlined,
                    ][index],
                    color: amber,
                  ),
                  title: Text(meals[index]),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheet, index),
                ),
            ],
          ),
        ),
      ),
    );
    if (slot != null && mounted) await pickForSlot(slot);
  }

  static const journalInk = Color(0xff191d16);
  static const journalPanel = Color(0xff24281e);
  static const journalEdge = Color(0xff3d4132);
  static const journalGold = Color(0xfff0bc78);
  static const editorial = TextStyle(
    fontFamily: 'Georgia',
    fontFamilyFallback: ['Times New Roman', 'serif'],
    color: ivory,
    height: 1.03,
  );

  Widget menu() {
    final week = monday(day);
    final now = DateTime.now();
    final featured = recipeOfDay(p, now);
    final today = DateUtils.isSameDay(day, now);
    final empty = List.generate(
      meals.length,
      (slot) => p.entry(day, slot),
    ).every((entry) => entry == null);
    final greeting = now.hour < 12
        ? 'ДОБРОЕ УТРО'
        : now.hour < 18
        ? 'ДОБРЫЙ ДЕНЬ'
        : 'ДОБРЫЙ ВЕЧЕР';
    final dateText = MaterialLocalizations.of(
      context,
    ).formatFullDate(day).replaceFirst(RegExp(r',? +\d{4}(?:\s*г\.)?$'), '');
    return LayoutBuilder(
      builder: (context, box) {
        final phone = box.maxWidth < 560;
        final side = phone ? 20.0 : 32.0;
        final heroHeight = (box.maxHeight * (phone ? .355 : .46))
            .clamp(196.0, phone ? 325.0 : 445.0)
            .toDouble();
        return ColoredBox(
          color: journalInk,
          child: ListView(
            key: const PageStorageKey('home-menu-list'),
            padding: EdgeInsets.zero,
            children: [
              const SizedBox(height: 7),
              SizedBox(
                key: const ValueKey('home-portrait'),
                height: heroHeight,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: LivingCoverPhoto(
                        key: const ValueKey('home-cover-image'),
                        alignment: Alignment(phone ? .64 : .55, -1),
                        active: widget.animateCover && tab == _KitchenTab.menu,
                      ),
                    ),
                    Positioned(
                      left: box.maxWidth * (phone ? .075 : .15),
                      bottom: 0,
                      width: (box.maxWidth * .28).clamp(74.0, 145.0).toDouble(),
                      child: const CoverFlourDetail(),
                    ),
                    const Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color(0x30211914),
                              Color(0x00211914),
                              Color(0x8c191d16),
                            ],
                            stops: [0, .16, 1],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 5,
                      left: side,
                      right: side - 4,
                      child: Row(
                        children: [
                          const Icon(
                            Icons.eco_outlined,
                            color: journalGold,
                            size: 21,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Стася готовит',
                              style: TextStyle(
                                fontFamily: 'Georgia',
                                fontFamilyFallback: [
                                  'Times New Roman',
                                  'serif',
                                ],
                                color: ivory,
                                fontSize: 25,
                              ),
                            ),
                          ),
                          const SizedBox(height: 48, width: 48),
                        ],
                      ),
                    ),
                    const Positioned(
                      left: 0,
                      right: 0,
                      bottom: -1,
                      height: 23,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: journalInk,
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(33),
                          ),
                          border: Border(top: BorderSide(color: journalEdge)),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(side, 0, side, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(width: 19, height: 2, color: journalGold),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            greeting,
                            style: const TextStyle(
                              color: journalGold,
                              letterSpacing: 1.55,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Flexible(
                          child: TextButton(
                            onPressed: changeDay,
                            style: TextButton.styleFrom(
                              foregroundColor: muted,
                              minimumSize: const Size(0, 40),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                            ),
                            child: Text(
                              dateText,
                              textAlign: TextAlign.right,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                    ),
                    Semantics(
                      header: true,
                      child: Text(
                        'Что приготовим',
                        key: const ValueKey('home-menu-day'),
                        style: editorial.copyWith(
                          fontSize: phone ? 39 : 52,
                          letterSpacing: -.8,
                        ),
                      ),
                    ),
                    Text(
                      today ? 'сегодня?' : 'на этот день?',
                      style: editorial.copyWith(
                        color: journalGold,
                        fontStyle: FontStyle.italic,
                        fontSize: phone ? 37 : 48,
                      ),
                    ),
                    const SizedBox(height: 11),
                    if (!p.loadError)
                      Row(
                        children: [
                          for (var i = 0; i < 7; i++) ...[
                            if (i > 0) const SizedBox(width: 4),
                            Expanded(child: weekDayTile(plusDays(week, i))),
                          ],
                        ],
                      ),
                    const SizedBox(height: 10),
                    if (empty && !p.loadError)
                      Container(
                        key: const ValueKey('home-empty-menu'),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            begin: Alignment.bottomLeft,
                            end: Alignment.topRight,
                            colors: [journalPanel, Color(0xff383426)],
                          ),
                          border: Border.all(color: journalEdge),
                          borderRadius: BorderRadius.circular(23),
                        ),
                        padding: const EdgeInsets.fromLTRB(17, 15, 17, 15),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              today ? 'МЕНЮ НА СЕГОДНЯ' : 'МЕНЮ НА ДЕНЬ',
                              style: const TextStyle(
                                color: journalGold,
                                fontSize: 10,
                                letterSpacing: 1.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              today
                                  ? 'На сегодня пока свободно'
                                  : 'День пока свободен',
                              style: editorial.copyWith(
                                fontSize: phone ? 26 : 34,
                              ),
                            ),
                            const SizedBox(height: 5),
                            const Text(
                              'Начни с любимого блюда.',
                              style: TextStyle(color: muted, fontSize: 13),
                            ),
                            const SizedBox(height: 11),
                            FilledButton.icon(
                              key: const ValueKey('home-choose-dish'),
                              onPressed: startPlanning,
                              style: FilledButton.styleFrom(
                                backgroundColor: journalGold,
                              ),
                              iconAlignment: IconAlignment.end,
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                size: 19,
                              ),
                              label: const Text('Выбрать блюдо'),
                            ),
                          ],
                        ),
                      ),
                    if (featured case (final recipe, final methods))
                      Card(
                        key: const ValueKey('recipe-of-day'),
                        color: journalPanel,
                        child: ListTile(
                          onTap: () => openRecipe(recipe, methods),
                          leading: SizedBox(
                            height: 46,
                            width: 46,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: FoodPhoto(recipe.art),
                            ),
                          ),
                          title: const Text(
                            'Рецепт дня',
                            style: TextStyle(
                              color: journalGold,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            recipe.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: const Icon(
                            Icons.chevron_right_rounded,
                            color: journalGold,
                          ),
                        ),
                      ),
                    if (!empty && !p.loadError)
                      for (var slot = 0; slot < meals.length; slot++)
                        mealCard(slot),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget weekDayTile(DateTime value) {
    final selected = DateUtils.isSameDay(day, value);
    return Semantics(
      button: true,
      selected: selected,
      label: MaterialLocalizations.of(context).formatFullDate(value),
      excludeSemantics: true,
      child: Material(
        key: ValueKey('home-day-${dateKey(value)}'),
        color: selected ? journalGold : journalPanel,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            color: selected ? const Color(0xffffd6a4) : journalEdge,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => setState(() => day = value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  const [
                    'ПН',
                    'ВТ',
                    'СР',
                    'ЧТ',
                    'ПТ',
                    'СБ',
                    'ВС',
                  ][value.weekday - 1],
                  style: TextStyle(
                    color: selected ? const Color(0xff744b26) : muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 9,
                  ),
                ),
                Text(
                  value.day.toString(),
                  style: TextStyle(
                    color: selected ? const Color(0xff271d12) : ivory,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget mealCard(int slot) {
    final entry = p.entry(day, slot);
    final recipe = entry == null ? null : p.byId[entry.recipeId];
    final method = entry == null ? null : p.methodFor(entry);
    return Card(
      color: surface,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              meals[slot],
              style: const TextStyle(color: amber, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            if (entry == null || recipe == null || method == null)
              OutlinedButton.icon(
                onPressed: p.loadError ? null : () => pickForSlot(slot),
                icon: const Icon(Icons.add),
                label: const Text('Выбрать блюдо'),
              )
            else ...[
              Row(
                children: [
                  SizedBox(
                    width: 58,
                    height: 58,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: FoodPhoto(recipe.art),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          recipe.title,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        Text(
                          method.canScale
                              ? '${method.title} · Порций: ${entry.portionsFor(method)}'
                              : '${method.title} · Количество из рецепта',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  OutlinedButton(
                    onPressed: () => openRecipe(
                      recipe,
                      recipe.versions.where((m) => !m.needsReview).toList(),
                      slot: slot,
                      original: entry,
                    ),
                    child: const Text('Изменить'),
                  ),
                  OutlinedButton(
                    onPressed: p.loadError ? null : () => pickForSlot(slot),
                    child: const Text('Заменить'),
                  ),
                  TextButton(
                    onPressed: () => removeMeal(slot),
                    child: const Text('Удалить'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> clearShoppingCart() async {
    final date = day;
    final week = weekly;
    if (!await confirm(
          'Очистить корзину?',
          'Удалим продукты, добавленные вручную или из рецептов, '
              '${week ? 'за выбранную неделю' : 'за выбранный день'}. '
              'Блюда в меню и покупки из меню останутся.',
          'Очистить',
        ) ||
        !mounted) {
      return;
    }
    final saved = await p.clearShoppingCart(date, week);
    if (mounted) {
      feedback(
        saved
            ? 'Корзина очищена. Покупки из меню остались.'
            : 'Не удалось сохранить очистку на устройстве.',
      );
    }
  }

  Widget shopping() {
    final items = p.shopping(day, weekly);
    final count = items.where((l) => p.checked(day, weekly, l)).length;
    final hidden = p.hiddenShopping(day, weekly);
    final staples = p.cookingStaples(day, weekly);
    final cart = p.cartEntries(day, weekly);
    final canClearCart =
        cart.isNotEmpty || items.any((line) => line.key.startsWith('manual:'));
    final start = monday(day);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        BannerBlock(
          'Покупки',
          items.isEmpty
              ? 'Добавьте рецепт в меню или прямо в покупки.'
              : 'Куплено: $count из ${items.length}',
          null,
        ),
        const SizedBox(height: 12),
        dayBar(),
        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: const Text('День'),
              selected: !weekly,
              onSelected: (_) => setState(() => weekly = false),
            ),
            ChoiceChip(
              label: const Text('Неделя'),
              selected: weekly,
              onSelected: (_) => setState(() => weekly = true),
            ),
          ],
        ),
        if (weekly)
          Text('${shortDate(start)} — ${shortDate(plusDays(start, 6))}'),
        const Padding(
          padding: EdgeInsets.only(top: 5, bottom: 8),
          child: Text(
            'Отметки для дня и недели ведутся отдельно.',
            style: TextStyle(color: muted),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton.tonalIcon(
              key: const ValueKey('shopping-add-manual'),
              onPressed: p.loadError
                  ? null
                  : () => editShoppingProduct(context, p, day, weekly),
              icon: const Icon(Icons.add_shopping_cart),
              label: const Text('Добавить продукт'),
            ),
            TextButton.icon(
              key: const ValueKey('shopping-clear-cart'),
              onPressed: p.loadError || !canClearCart
                  ? null
                  : clearShoppingCart,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Очистить корзину'),
            ),
          ],
        ),
        if (items.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Копировать список'),
              onPressed: () async {
                final text = items
                    .where((l) => !p.checked(day, weekly, l))
                    .map((l) => '• ${l.name} · ${l.detail}')
                    .join('\n');
                if (text.isEmpty) {
                  feedback('Все покупки отмечены.');
                  return;
                }
                try {
                  await Clipboard.setData(ClipboardData(text: text));
                  feedback('Скопированы неотмеченные покупки.');
                } on Object {
                  feedback('Не удалось скопировать список.');
                }
              },
            ),
          ),
        for (final row in cart)
          if (p.byId[row.entry.recipeId] case final Recipe dish)
            Card(
              child: ListTile(
                key: ValueKey(
                  'cart-${Planner.cartKey(row.entry)}-${dateKey(row.date)}',
                ),
                leading: const Icon(Icons.playlist_add_check, color: amber),
                title: Text(dish.title),
                subtitle: Text('Из рецепта · ${shortDate(row.date)}'),
                trailing: IconButton(
                  tooltip: 'Убрать добавление из рецепта',
                  onPressed: () {
                    p.removeFromCart(row.date, row.entry);
                    feedback('Добавление убрано. Покупки из меню не изменены.');
                  },
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
        if (items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text('На этот период список пуст.'),
          ),
        for (final line in items)
          Card(
            color: surface,
            child: Row(
              children: [
                Expanded(
                  child: CheckboxListTile(
                    key: ValueKey(line.key),
                    secondary: SizedBox(
                      width: 45,
                      height: 45,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(9),
                        child: FoodPhoto(
                          line.photoId ?? line.key.split('|').first,
                          ingredient: true,
                          fallback: Icons.eco_outlined,
                        ),
                      ),
                    ),
                    title: Text(line.name),
                    subtitle: Text(line.detail),
                    value: p.checked(day, weekly, line),
                    onChanged: (on) => p.check(day, weekly, line, on == true),
                  ),
                ),
                ShoppingItemActions(
                  planner: p,
                  day: day,
                  weekly: weekly,
                  line: line,
                ),
              ],
            ),
          ),
        if (hidden.isNotEmpty)
          ExpansionTile(
            key: const ValueKey('shopping-hidden'),
            title: Text('Уже есть дома · ${hidden.length}'),
            children: [
              for (final line in hidden)
                ListTile(
                  title: Text(line.name),
                  trailing: TextButton(
                    onPressed: () =>
                        p.restoreShoppingAdjustment(day, weekly, line),
                    child: const Text('Вернуть'),
                  ),
                ),
            ],
          ),
        if (staples.isNotEmpty)
          ExpansionTile(
            title: Text('Мелочи для готовки · ${staples.length}'),
            subtitle: const Text('Не включены в покупки'),
            children: [
              for (final line in staples)
                ListTile(
                  title: Text(line.name),
                  subtitle: Text(line.detail),
                  trailing: IconButton(
                    tooltip: 'Добавить вручную',
                    icon: const Icon(Icons.add_shopping_cart_outlined),
                    onPressed: p.loadError
                        ? null
                        : () => editShoppingProduct(
                            context,
                            p,
                            day,
                            weekly,
                            suggestedName: line.name,
                          ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class Frame extends StatelessWidget {
  final Widget child;
  final bool compact;
  const Frame({super.key, required this.child, this.compact = false});
  @override
  Widget build(BuildContext context) => Center(
    heightFactor: compact ? 1 : null,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1050),
      child: child,
    ),
  );
}

class BannerBlock extends StatelessWidget {
  final String title, caption;
  final String? eyebrow;
  const BannerBlock(this.title, this.caption, this.eyebrow, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(23),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xff30271d), Color(0xff1e1e1b)],
      ),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow case final String label) ...[
          Text(
            label,
            style: const TextStyle(
              color: Color(0xfff1cc86),
              letterSpacing: 2,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
        ],
        Text(
          title,
          style: const TextStyle(
            color: ivory,
            fontSize: 33,
            height: 1.08,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        Text(caption, style: const TextStyle(color: Color(0xfff6f1dd))),
      ],
    ),
  );
}

class Catalog extends StatefulWidget {
  final Planner planner;
  final void Function(Recipe, List<Method>) onPick;
  final Future<void> Function()? onConfigureEquipment;
  final String initialMeal;
  final Favorites? favorites;
  const Catalog({
    super.key,
    required this.planner,
    required this.onPick,
    this.onConfigureEquipment,
    this.initialMeal = '',
    this.favorites,
  });
  @override
  State<Catalog> createState() => _CatalogState();
}

class _CatalogState extends State<Catalog> {
  String category = 'Все', query = '', pasta = '', appliance = '';
  late String mealFilter = widget.initialMeal;
  static const pageSize = 18;
  final search = TextEditingController();
  final scroll = ScrollController();
  int limit = 0, page = 0;
  bool homeOnly = false, showAll = false, favoritesOnly = false;
  bool get isHome =>
      !showAll &&
      !favoritesOnly &&
      query.trim().isEmpty &&
      category == 'Все' &&
      appliance.isEmpty &&
      mealFilter.isEmpty &&
      limit == 0 &&
      !homeOnly;

  @override
  void dispose() {
    search.dispose();
    scroll.dispose();
    super.dispose();
  }

  void updateFilters(VoidCallback change) => setState(() {
    change();
    page = 0;
  });

  void goHome() {
    FocusManager.instance.primaryFocus?.unfocus();
    search.clear();
    updateFilters(() {
      query = '';
      category = 'Все';
      appliance = '';
      mealFilter = '';
      pasta = '';
      limit = 0;
      homeOnly = false;
      showAll = false;
      favoritesOnly = false;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  int get filterCount =>
      (category == 'Все' ? 0 : 1) +
      (appliance.isEmpty && !homeOnly ? 0 : 1) +
      (mealFilter.isEmpty ? 0 : 1) +
      (category == 'Макароны' && pasta.isNotEmpty ? 1 : 0) +
      (limit == 0 ? 0 : 1);

  Future<void> filters(List<String> pastaTypes) async {
    FocusManager.instance.primaryFocus?.unfocus();
    var nextCategory = category, nextPasta = pasta, nextMeal = mealFilter;
    var nextEquipment = homeOnly ? 'home' : appliance;
    var nextLimit = limit;
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => FractionallySizedBox(
          heightFactor: .84,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 10, 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Фильтры',
                          style: Theme.of(context).textTheme.headlineSmall,
                        ),
                      ),
                      TextButton(
                        onPressed: () => update(() {
                          nextCategory = 'Все';
                          nextEquipment = '';
                          nextPasta = '';
                          nextMeal = '';
                          nextLimit = 0;
                        }),
                        child: const Text('Сбросить'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    children: [
                      const Text(
                        'Техника',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Один прибор: только способы без дополнительной техники.',
                        style: TextStyle(color: muted),
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 7,
                        children: [
                          for (final entry in {
                            '': 'Любая',
                            ...appliances,
                            'home': 'Моя техника',
                          }.entries)
                            ChoiceChip(
                              key: ValueKey('equipment-${entry.key}'),
                              label: Text(entry.value),
                              selected: entry.key == nextEquipment,
                              onSelected: (_) =>
                                  update(() => nextEquipment = entry.key),
                            ),
                        ],
                      ),
                      if (nextEquipment == 'home') ...[
                        Text(
                          widget.planner.equipment.isEmpty
                              ? 'Приборы ещё не отмечены.'
                              : widget.planner.equipment
                                    .map((k) => appliances[k] ?? k)
                                    .join(', '),
                        ),
                        if (widget.onConfigureEquipment != null)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () async {
                                await widget.onConfigureEquipment!();
                                if (context.mounted) update(() {});
                              },
                              child: const Text('Настроить мою технику'),
                            ),
                          ),
                      ],
                      const SizedBox(height: 14),
                      const Text(
                        'Категория',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Wrap(
                        spacing: 7,
                        children: [
                          for (final c in categories)
                            ChoiceChip(
                              label: Text(c),
                              selected: nextCategory == c,
                              onSelected: (_) => update(() {
                                nextCategory = c;
                                if (c != 'Макароны') nextPasta = '';
                              }),
                            ),
                        ],
                      ),
                      if (nextCategory == 'Макароны') ...[
                        const SizedBox(height: 12),
                        const Text(
                          'Вид пасты',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Wrap(
                          spacing: 7,
                          children: [
                            for (final t in ['', ...pastaTypes])
                              ChoiceChip(
                                label: Text(t.isEmpty ? 'Любой' : t),
                                selected: nextPasta == t,
                                onSelected: (_) => update(() => nextPasta = t),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      const Text(
                        'Приём пищи',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Wrap(
                        spacing: 7,
                        children: [
                          for (final m in ['', ...meals])
                            ChoiceChip(
                              label: Text(m.isEmpty ? 'Любой' : m),
                              selected: nextMeal == m,
                              onSelected: (_) => update(() => nextMeal = m),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Общее время',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Используем верхнюю границу полного времени. Блюда без оценки не попадут в выдачу.',
                        style: TextStyle(color: muted),
                      ),
                      Wrap(
                        spacing: 7,
                        children: [
                          for (final n in [0, 15, 20, 30, 45, 60, 90])
                            ChoiceChip(
                              label: Text(n == 0 ? 'Любое' : 'До $n мин'),
                              selected: nextLimit == n,
                              onSelected: (_) => update(() => nextLimit = n),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
                  child: FilledButton(
                    key: const ValueKey('apply-catalog-filters'),
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Показать рецепты'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != true || !mounted) return;
    updateFilters(() {
      homeOnly = nextEquipment == 'home';
      appliance = homeOnly ? '' : nextEquipment;
      category = nextCategory;
      pasta = nextPasta;
      mealFilter = nextMeal;
      limit = nextLimit;
      showAll = true;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Widget ideas(Planner planner) {
    final ideas = dinnerIdeas(planner, DateTime.now());
    if (ideas.isEmpty) return const SizedBox.shrink();
    final (featured, featuredMethods) = ideas.first;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 17),
        Text(
          'Идеи на ужин',
          style: Theme.of(
            context,
          ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 10),
        Semantics(
          button: true,
          label: 'Открыть рецепт: ${featured.title}',
          child: InkWell(
            key: const ValueKey('home-featured'),
            borderRadius: BorderRadius.circular(26),
            onTap: () => widget.onPick(featured, featuredMethods),
            child: DishHero(
              dish: featured.art,
              title: featured.title,
              caption: 'Открыть рецепт →',
              eyebrow: 'ИДЕЯ НА СЕГОДНЯ',
            ),
          ),
        ),
        if (ideas.length > 1) const SizedBox(height: 9),
        for (final (recipe, methods) in ideas.skip(1))
          Card(
            key: ValueKey('home-idea-${recipe.id}'),
            child: ListTile(
              onTap: () => widget.onPick(recipe, methods),
              leading: SizedBox(
                width: 50,
                height: 50,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: FoodPhoto(recipe.art),
                ),
              ),
              title: Text(
                recipe.title,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              trailing: const Icon(Icons.chevron_right, color: amber),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.planner;
    final pastaTypes =
        p.recipes.map((r) => r.pasta).whereType<String>().toSet().toList()
          ..sort();
    final matches = <(Recipe, List<Method>)>[];
    for (final recipe in isHome ? const <Recipe>[] : p.recipes) {
      if (favoritesOnly && widget.favorites?.contains(recipe.id) != true) {
        continue;
      }
      if (mealFilter.isNotEmpty && !recipe.servesAt(mealFilter)) continue;
      if (category == 'ПП'
          ? !recipe.pp
          : category != 'Все' && recipe.category != category) {
        continue;
      }
      if (category == 'Макароны' && pasta.isNotEmpty && recipe.pasta != pasta) {
        continue;
      }
      final variants = recipe.versions
          .where(
            (m) =>
                !m.needsReview &&
                recipe.matchesText(query, m) &&
                (limit == 0 || m.within(limit)) &&
                (appliance.isEmpty || m.usesOnly(appliance)) &&
                (!homeOnly ||
                    (p.equipment.containsAll(m.equipment) &&
                        m.extraEquipment.isEmpty)),
          )
          .toList();
      if (variants.isNotEmpty) matches.add((recipe, variants));
    }
    final pages = (matches.length + pageSize - 1) ~/ pageSize;
    final current = pages == 0 ? 0 : page.clamp(0, pages - 1);
    final start = current * pageSize;
    final visible = matches.skip(start).take(pageSize).toList();
    void changePage(int next) {
      setState(() => page = next);
      if (scroll.hasClients) scroll.jumpTo(0);
    }

    return CustomScrollView(
      controller: scroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isHome) ...[
                  TextButton.icon(
                    key: const ValueKey('catalog-home'),
                    onPressed: goHome,
                    icon: const Icon(Icons.arrow_back),
                    label: const Text('На главную'),
                  ),
                  const SizedBox(height: 4),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: search,
                        onChanged: (s) {
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          updateFilters(() => query = s);
                        },
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) =>
                            FocusManager.instance.primaryFocus?.unfocus(),
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.search),
                          hintText: 'Блюдо или ингредиент',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      key: const ValueKey('catalog-filter-button'),
                      onPressed: () => filters(pastaTypes),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 11),
                      ),
                      icon: Badge(
                        label: Text('$filterCount'),
                        isLabelVisible: filterCount > 0,
                        child: const Icon(Icons.tune_rounded, size: 18),
                      ),
                      label: const Text('Фильтры'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (widget.favorites != null)
                  FilterChip(
                    key: const ValueKey('catalog-favorites'),
                    label: const Text('Избранное'),
                    avatar: Icon(
                      favoritesOnly ? Icons.favorite : Icons.favorite_border,
                      size: 17,
                    ),
                    selected: favoritesOnly,
                    onSelected: (value) =>
                        updateFilters(() => favoritesOnly = value),
                  ),
                if (isHome) ...[
                  Text(
                    'Категории',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                if (isHome)
                  Wrap(
                    spacing: 7,
                    children: [
                      for (final c in categories.where((c) => c != 'Все'))
                        ChoiceChip(
                          label: Text(c),
                          selected: category == c,
                          onSelected: (_) => updateFilters(() {
                            category = c;
                            if (c == "Все") showAll = true;
                          }),
                        ),
                    ],
                  ),
                if (isHome) ...[
                  const SizedBox(height: 7),
                  OutlinedButton.icon(
                    key: const ValueKey('open-all-recipes'),
                    onPressed: () {
                      updateFilters(() => showAll = true);
                      if (scroll.hasClients) scroll.jumpTo(0);
                    },
                    icon: const Icon(Icons.grid_view_rounded),
                    label: const Text('Весь каталог'),
                  ),
                  ideas(p),
                ] else ...[
                  if (filterCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(
                        [
                          if (appliance.isNotEmpty)
                            'Только ${appliances[appliance]}',
                          if (homeOnly) 'Моя техника',
                          if (category != 'Все') category,
                          if (category == 'Макароны' && pasta.isNotEmpty) pasta,
                          if (mealFilter.isNotEmpty) mealFilter,
                          if (limit > 0) 'До $limit мин',
                        ].join(' · '),
                        key: const ValueKey('catalog-active-filters'),
                        style: const TextStyle(
                          color: amber,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  if (homeOnly && p.equipment.isEmpty)
                    const Text(
                      'В «Моей технике» ничего не выбрано. Сейчас видны только блюда без приборов.',
                    ),
                  const SizedBox(height: 8),
                  Text(
                    matches.isEmpty
                        ? (favoritesOnly
                              ? 'В избранном нет подходящих рецептов. Добавляйте их сердечком в карточке.'
                              : 'Ничего не найдено. Попробуйте изменить фильтры.')
                        : 'Показано ${start + 1}–${start + visible.length} из ${matches.length}',
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!isHome)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            sliver: SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (_, i) {
                final (recipe, versions) = visible[i];
                final timed = versions.where((m) => m.minutes != null).toList()
                  ..sort((a, b) => a.minutes!.compareTo(b.minutes!));
                final extra = [
                  if (timed.isNotEmpty && timed.first.timing != null)
                    timed.first.timing!,
                  versions.map((m) => m.title).join(' / '),
                ].join(' · ');
                final nutrition = recipe.nutrition;
                return Card(
                  color: surface,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    leading: SizedBox(
                      width: 58,
                      height: 58,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: FoodPhoto(
                          recipe.art,
                          fallback: switch (recipe.category) {
                            'Макароны' => Icons.ramen_dining,
                            'Супы' => Icons.soup_kitchen,
                            'Салаты' => Icons.eco_outlined,
                            'Завтраки' => Icons.free_breakfast_outlined,
                            _ => Icons.dinner_dining,
                          },
                        ),
                      ),
                    ),
                    title: Text(
                      recipe.title,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      [
                        extra,
                        if (category == 'ПП')
                          nutrition == null
                              ? 'КБЖУ пока нет'
                              : nutritionText(nutrition),
                      ].join('\n'),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => widget.onPick(recipe, versions),
                  ),
                );
              },
            ),
          ),
        if (!isHome && pages > 1)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 17),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: current > 0
                        ? () => changePage(current - 1)
                        : null,
                    child: const Text('Назад'),
                  ),
                  Text('${current + 1} / $pages'),
                  FilledButton(
                    onPressed: current + 1 < pages
                        ? () => changePage(current + 1)
                        : null,
                    child: const Text('Дальше'),
                  ),
                ],
              ),
            ),
          ),
        if (isHome) const SliverToBoxAdapter(child: SizedBox(height: 16)),
      ],
    );
  }
}

String nutritionText(Map<String, num> n) =>
    '≈ ${n["kcal"]} ккал · Б ${n["protein"]} г · Ж ${n["fat"]} г · У ${n["carbs"]} г / порция';

class Draft {
  final DateTime day;
  final int meal;
  final Entry entry;
  const Draft(this.day, this.meal, this.entry);
}

class RecipePage extends StatefulWidget {
  final Recipe recipe;
  final List<Method> versions;
  final DateTime initialDay;
  final int? slot;
  final Entry? original;
  final void Function(RecipeQuestionContext)? onAsk;
  final Favorites? favorites;
  const RecipePage({
    super.key,
    required this.recipe,
    required this.versions,
    required this.initialDay,
    this.slot,
    this.original,
    this.onAsk,
    this.favorites,
  });
  @override
  State<RecipePage> createState() => _RecipePageState();
}

class _RecipePageState extends State<RecipePage> {
  late Method method = widget.versions.firstWhere(
    (m) => m.id == widget.original?.methodId,
    orElse: () => widget.versions.first,
  );
  late int portions =
      widget.original?.portionsFor(method) ?? method.servings ?? 1;
  late int meal = widget.slot ?? widget.recipe.defaultMeal;
  late DateTime day = widget.initialDay;
  bool changedPortions = false;
  bool savingFavorite = false;
  @override
  Widget build(BuildContext context) {
    final recipe = widget.recipe;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Рецепт'),
        actions: [
          if (widget.favorites case final favorites?)
            IconButton(
              key: const ValueKey('recipe-favorite'),
              tooltip: favorites.contains(recipe.id)
                  ? 'Убрать из избранного'
                  : 'В избранное',
              onPressed: savingFavorite
                  ? null
                  : () async {
                      setState(() => savingFavorite = true);
                      final saved = await favorites.toggle(recipe.id);
                      if (!context.mounted) return;
                      setState(() => savingFavorite = false);
                      if (!saved) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Не удалось сохранить избранное.'),
                          ),
                        );
                      }
                    },
              icon: Icon(
                favorites.contains(recipe.id)
                    ? Icons.favorite
                    : Icons.favorite_border,
              ),
            ),
          if (widget.onAsk != null)
            TextButton.icon(
              key: const ValueKey('ask-recipe'),
              onPressed: () => widget.onAsk!(
                RecipeQuestionContext(recipe, method, portions),
              ),
              icon: const Icon(Icons.chat_bubble_outline, size: 19),
              label: const Text('Спросить'),
            ),
        ],
      ),
      body: Frame(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DishHero(
              dish: recipe.art,
              title: recipe.title,
              caption: [
                if (method.timing != null) method.timing!,
                method.title,
              ].join(' · '),
              eyebrow: recipe.category.toUpperCase(),
            ),
            const SizedBox(height: 16),
            if (recipe.description?.isNotEmpty == true) ...[
              Text(
                recipe.description!,
                style: const TextStyle(color: muted, height: 1.4),
              ),
              const SizedBox(height: 10),
            ],
            if (widget.versions.length > 1)
              Wrap(
                spacing: 8,
                children: [
                  for (final m in widget.versions)
                    ChoiceChip(
                      label: Text(m.title),
                      selected: m.id == method.id,
                      onSelected: (_) => setState(() {
                        if (!changedPortions && widget.original == null) {
                          portions = m.servings ?? 1;
                        }
                        method = m;
                      }),
                    ),
                ],
              ),
            Text(
              method.equipment.isEmpty && method.extraEquipment.isEmpty
                  ? 'Техника не указана'
                  : [
                      ...method.equipment.map((k) => appliances[k] ?? k),
                      ...method.extraEquipment,
                    ].join(' + '),
            ),
            if (method.mode != null ||
                method.temperature != null ||
                method.model != null)
              Card(
                margin: const EdgeInsets.only(top: 12),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Настройки приготовления',
                        style: TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 6),
                      if (method.mode != null) Text('Режим: ${method.mode}'),
                      if (method.temperature != null)
                        Text(
                          'Температура: ${method.temperature}${method.temperatureMax == null ? "" : "–${method.temperatureMax}"} °C',
                        ),
                      if (method.model != null)
                        Text('Для модели: ${method.model}'),
                      if (method.model == 'BORK G510')
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                            'FUNCTION: программа. TEMP/TIME: температура и таймер. START/CANCEL: запуск. Время в шагах ориентировочное.',
                            style: TextStyle(color: muted),
                          ),
                        )
                      else if (method.model == 'BORK U804')
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                            'Сверяйте порядок и тип программы с шагами. Для автоматических программ время определяет прибор.',
                            style: TextStyle(color: muted),
                          ),
                        )
                      else if (method.equipment.contains('airfryer') ||
                          method.equipment.contains('multicooker'))
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                            'Название кнопки зависит от модели. Время в шагах ориентировочное.',
                            style: TextStyle(color: muted),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            if (recipe.nutrition case final Map<String, num> n)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${nutritionText(n)}\nКБЖУ ориентировочные, для базового рецепта.',
                ),
              )
            else if (recipe.pp)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('КБЖУ пока нет', style: TextStyle(color: muted)),
              ),
            const SizedBox(height: 12),
            if (!method.canScale)
              Text(
                method.servingsText?.isNotEmpty == true
                    ? 'Выход: ${method.servingsText}. Количество продуктов из оригинала.'
                    : 'Количество порций не указано. Пропорции из оригинала.',
              )
            else
              Row(
                children: [
                  const Text(
                    'Порции',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    tooltip: 'Уменьшить порции',
                    onPressed: portions > 1
                        ? () => setState(() {
                            portions--;
                            changedPortions = true;
                          })
                        : null,
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text('$portions', key: const ValueKey('portion-count')),
                  IconButton(
                    tooltip: 'Увеличить порции',
                    onPressed: portions < 24
                        ? () => setState(() {
                            portions++;
                            changedPortions = true;
                          })
                        : null,
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
            if (method.canScale && method.servingsText?.isNotEmpty == true)
              Text(method.servingsText!, style: const TextStyle(color: muted)),
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 14, 2, 12),
              child: Text(
                'Ингредиенты',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            LayoutBuilder(
              builder: (context, size) {
                final columns = size.maxWidth >= 680
                    ? 4
                    : (size.maxWidth >= 310 ? 2 : 1);
                return Wrap(
                  spacing: 9,
                  runSpacing: 9,
                  children: [
                    for (final i in method.ingredients)
                      SizedBox(
                        width: (size.maxWidth - 9 * (columns - 1)) / columns,
                        child: Card(
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 46,
                                  height: 46,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(9),
                                    child: FoodPhoto(
                                      i.art,
                                      ingredient: true,
                                      fallback: Icons.eco_outlined,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        i.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        method.amountFor(i, portions),
                                        style: const TextStyle(
                                          color: muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 13),
            if (method.safetyNote?.isNotEmpty == true)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.info_outline, color: amber),
                  title: const Text('Важно при готовке'),
                  subtitle: Text(method.safetyNote!),
                ),
              ),
            cookingSteps(),
            if (recipe.sourceUrl != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Оригинал рецепта'),
                  onPressed: () async {
                    final uri = Uri.tryParse(recipe.sourceUrl!);
                    if (uri != null &&
                        (uri.scheme == 'https' || uri.scheme == 'http')) {
                      await launchUrl(uri);
                    }
                  },
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: const BoxDecoration(
          color: surface,
          border: Border(top: BorderSide(color: stroke)),
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Frame(
            compact: true,
            child: SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 7,
                children: [
                  if (method.steps.isNotEmpty)
                    FilledButton.icon(
                      key: const ValueKey('open-cook-mode'),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => CookModePage(
                            recipeTitle: recipe.title,
                            method: method,
                            portions: portions,
                          ),
                        ),
                      ),
                      icon: const Icon(Icons.soup_kitchen_outlined),
                      label: const Text('Готовлю'),
                    ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('open-planning'),
                    onPressed: plan,
                    icon: const Icon(Icons.event_available_outlined),
                    label: Text(
                      widget.original != null
                          ? 'Изменить в меню'
                          : method.canScale
                          ? 'В меню · $portions порц.'
                          : 'В меню',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> plan() async {
    var plannedDay = day;
    var plannedMeal = meal;
    var plannedPortions = portions;
    final draft = await showModalBottomSheet<Draft>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (ctx, update) => SafeArea(
          top: false,
          child: Frame(
            compact: true,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Запланировать блюдо',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${widget.recipe.title} · ${method.title}',
                    style: const TextStyle(color: muted),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.event),
                        label: Text(
                          '${weekdays[plannedDay.weekday - 1]}, ${shortDate(plannedDay)}',
                        ),
                        onPressed: widget.slot != null
                            ? null
                            : () async {
                                final picked = await showDatePicker(
                                  context: ctx,
                                  initialDate: plannedDay,
                                  firstDate: DateTime(2000),
                                  lastDate: DateTime(2100),
                                );
                                if (picked != null && ctx.mounted) {
                                  update(() => plannedDay = picked);
                                }
                              },
                      ),
                      DropdownButton<int>(
                        value: plannedMeal,
                        onChanged: widget.slot != null
                            ? null
                            : (v) {
                                if (v != null) update(() => plannedMeal = v);
                              },
                        items: [
                          for (var i = 0; i < meals.length; i++)
                            DropdownMenuItem(value: i, child: Text(meals[i])),
                        ],
                      ),
                    ],
                  ),
                  if (method.canScale)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text('Порции'),
                        IconButton(
                          tooltip: 'Уменьшить в меню',
                          onPressed: plannedPortions <= 1
                              ? null
                              : () => update(() => plannedPortions--),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text(
                          '$plannedPortions',
                          key: const ValueKey('planned-portion-count'),
                        ),
                        IconButton(
                          tooltip: 'Увеличить в меню',
                          onPressed: plannedPortions >= 24
                              ? null
                              : () => update(() => plannedPortions++),
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 9),
                      child: Text(
                        'В покупки попадут количества из рецепта без пересчёта.',
                      ),
                    ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: () => Navigator.pop(
                      sheet,
                      Draft(
                        plannedDay,
                        plannedMeal,
                        Entry(
                          widget.recipe.id,
                          method.id,
                          method.canScale ? plannedPortions : 1,
                          servingsChosen: method.canScale,
                        ),
                      ),
                    ),
                    child: Text(
                      widget.original == null
                          ? 'Добавить в меню'
                          : 'Сохранить изменения',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (draft != null && mounted) Navigator.pop(context, draft);
  }

  Widget cookingSteps() => Card(
    color: surface,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Приготовление',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
          if (!method.detailedSteps)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Краткая версия: детали нарезки или режима могут отсутствовать.',
                style: TextStyle(color: muted),
              ),
            ),
          const SizedBox(height: 6),
          for (var i = 0; i < method.steps.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 30,
                    child: Text(
                      '${i + 1}.',
                      style: const TextStyle(
                        color: amber,
                        fontWeight: FontWeight.w800,
                        height: 1.45,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          method.steps[i],
                          style: const TextStyle(height: 1.45),
                        ),
                        if (method.stepPhotos[i + 1] case final StepPhoto photo)
                          Padding(
                            padding: const EdgeInsets.only(top: 10, bottom: 6),
                            child: _StepIllustration(photo: photo),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

class _StepIllustration extends StatelessWidget {
  const _StepIllustration({required this.photo});
  final StepPhoto photo;

  String get assetPath => 'assets/photos/steps/${photo.asset}';

  void open(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Иллюстрация к шагу',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Закрыть',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Flexible(
                child: InteractiveViewer(
                  maxScale: 3,
                  child: Image.asset(assetPath, semanticLabel: photo.caption),
                ),
              ),
              const SizedBox(height: 10),
              Text(photo.caption, style: const TextStyle(color: muted)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          label: 'Увеличить иллюстрацию: ${photo.caption}',
          child: InkWell(
            key: ValueKey("step-photo-${photo.asset}"),
            onTap: () => open(context),
            borderRadius: BorderRadius.circular(13),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(13),
              child: AspectRatio(
                aspectRatio: 1.9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      assetPath,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => const Center(
                        child: Icon(
                          Icons.image_not_supported_outlined,
                          color: muted,
                        ),
                      ),
                    ),
                    const Positioned(
                      right: 8,
                      bottom: 8,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black87,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(7),
                          child: Icon(
                            Icons.zoom_in,
                            size: 18,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 5),
        const Text(
          'Иллюстрация к шагу',
          style: TextStyle(color: muted, fontSize: 12),
        ),
      ],
    );
  }
}
