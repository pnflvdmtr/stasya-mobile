// ignore_for_file: deprecated_member_use
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'domain.dart';
import 'food_art.dart';

/// One unambiguous documented duration in the step, not a recipe total.
class CookStepTiming {
  const CookStepTiming(this.lower, this.upper, this.label);

  final Duration lower, upper;
  final String label;

  static final _duration = RegExp(
    r'(?<![\d,.])(\d{1,3})(?:\s*[-–—]\s*(\d{1,3}))?\s*(мин(?:ут(?:а|ы|у)?)?|сек(?:унд(?:а|ы|у)?)?|час(?:а|ов)?|ч)(?![а-яё])',
    caseSensitive: false,
  );

  static CookStepTiming? fromText(String text) {
    final matches = _duration.allMatches(text).toList();
    // Multiple timings could be separate phases or "per side"; don't guess.
    if (matches.length != 1 ||
        RegExp(
          r'кажд\w*|с обеих сторон|с двух сторон',
          unicode: true,
          caseSensitive: false,
        ).hasMatch(text)) {
      return null;
    }
    final match = matches.single;
    final low = int.parse(match[1]!);
    final high = int.tryParse(match[2] ?? '') ?? low;
    final unit = match[3]!.toLowerCase();
    final multiplier = unit.startsWith('сек')
        ? 1
        : unit.startsWith('ч')
        ? 3600
        : 60;
    if (low <= 0 || high < low || high * multiplier > 86400) return null;
    final suffix = multiplier == 1
        ? 'сек'
        : multiplier == 60
        ? 'мин'
        : 'ч';
    return CookStepTiming(
      Duration(seconds: low * multiplier),
      Duration(seconds: high * multiplier),
      '${low == high ? low : '$low–$high'} $suffix',
    );
  }

  String get startLabel => lower == upper
      ? 'Таймер · $label'
      : 'Проверить через ${label.split('–').first} ${label.split(' ').last}';
}

class CookModePage extends StatefulWidget {
  const CookModePage({
    super.key,
    required this.recipeTitle,
    required this.method,
    this.portions,
    this.now = DateTime.now,
  });

  final String recipeTitle;
  final Method method;
  final int? portions;
  final DateTime Function() now;

  @override
  State<CookModePage> createState() => _CookModePageState();
}

class _CookModePageState extends State<CookModePage>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('stasya/cook_mode');
  final _scroll = ScrollController();
  int _index = 0;
  int? _timerStep;
  DateTime? _deadline;
  Timer? _ticker;
  bool _finished = false;
  bool _foreground = true;

  List<String> get _steps => widget.method.steps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _keepAwake(true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _scroll.dispose();
    _keepAwake(false);
    super.dispose();
  }

  static Future<void> _keepAwake(bool value) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      await _channel.invokeMethod<void>('setAwake', value);
    } on MissingPluginException {
      // The recipe is still usable on targets without the native bridge.
    } on PlatformException {
      // Wakelock is optional; cooking state must remain usable.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Inactive is also entered briefly for an OS overlay; keep the recipe state.
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _keepAwake(true);
      _refreshTimer();
      _armTicker();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      _keepAwake(false);
      _ticker?.cancel();
      _ticker = null;
    }
  }

  int get _secondsLeft {
    final milliseconds =
        _deadline?.difference(widget.now()).inMilliseconds ?? 0;
    return milliseconds > 0 ? (milliseconds + 999) ~/ 1000 : 0;
  }

  void _refreshTimer() {
    if (!mounted || _deadline == null || _finished) return;
    if (_secondsLeft == 0) {
      _ticker?.cancel();
      _ticker = null;
      setState(() => _finished = true);
      if (_foreground) unawaited(HapticFeedback.mediumImpact());
    } else {
      setState(() {});
    }
  }

  void _armTicker() {
    if (_deadline == null || _finished || !_foreground) return;
    _ticker ??= Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => _refreshTimer(),
    );
  }

  void _startTimer(CookStepTiming timing) {
    setState(() {
      _deadline = widget.now().add(timing.lower);
      _timerStep = _index + 1;
      _finished = false;
    });
    _armTicker();
  }

  void _clearTimer() {
    _ticker?.cancel();
    _ticker = null;
    setState(() {
      _timerStep = null;
      _deadline = null;
      _finished = false;
    });
  }

  void _move(int next) {
    setState(() => _index = next);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _close() async {
    if (_deadline != null && !_finished) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Выйти из готовки?'),
          content: const Text('Работающий таймер будет остановлен.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Остаться'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Выйти'),
            ),
          ],
        ),
      );
      if (!mounted || leave != true) return;
    }
    if (mounted) Navigator.pop(context);
  }

  String get _clock {
    final seconds = _secondsLeft;
    final hours = seconds ~/ 3600;
    final minutes = (seconds ~/ 60) % 60;
    final tail = (seconds % 60).toString().padLeft(2, '0');
    final middle = minutes.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$middle:$tail' : '$middle:$tail';
  }

  Widget _timerCard(BuildContext context) {
    final label = _finished
        ? 'Пора проверить блюдо'
        : 'Таймер · шаг $_timerStep';
    return Card(
      color: raised,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.timer_outlined, color: amber),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label),
                  Text(
                    _finished ? 'Время вышло' : _clock,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
            ),
            TextButton(
              onPressed: _clearTimer,
              child: Text(_finished ? 'Понятно' : 'Сбросить'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showIngredients() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) {
      final method = widget.method;
      final portions = widget.portions ?? method.servings ?? 1;
      return FractionallySizedBox(
        heightFactor: 0.75,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text(
              'Ингредиенты',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (method.canScale) Text('Порций: $portions'),
            if (method.ingredients.isEmpty)
              const Text('Ингредиенты не указаны.'),
            for (final ingredient in method.ingredients)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(ingredient.name),
                subtitle: Text(method.amountFor(ingredient, portions)),
              ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final method = widget.method;
    final count = _steps.length;
    if (count == 0) {
      return Scaffold(
        appBar: AppBar(title: const Text('Режим готовки')),
        body: const Center(child: Text('Шаги приготовления не указаны.')),
      );
    }
    final timing = CookStepTiming.fromText(_steps[_index]);
    final photo = method.stepPhotos[_index + 1];
    final applianceInfo = <String>[
      if (method.model != null) method.model!,
      if (method.mode != null) method.mode!,
      if (method.temperature != null)
        '${method.temperature}${method.temperatureMax == null ? '' : '–${method.temperatureMax}'} °C',
    ].join(' · ');
    return PopScope<void>(
      canPop: _deadline == null || _finished,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Режим готовки'),
          actions: [
            IconButton(
              tooltip: 'Ингредиенты',
              icon: const Icon(Icons.receipt_long_outlined),
              onPressed: _showIngredients,
            ),
          ],
          leading: IconButton(
            tooltip: 'Закрыть',
            icon: const Icon(Icons.close),
            onPressed: _close,
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
                  children: [
                    Text(
                      widget.recipeTitle,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    if (applianceInfo.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Для всего способа: $applianceInfo',
                        style: const TextStyle(color: muted),
                      ),
                    ],
                    if (method.canScale &&
                        widget.portions != null &&
                        widget.portions != method.servings) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Количество продуктов пересчитано в списке ингредиентов. '
                        'Значения в шагах могут быть для исходной порции.',
                        style: TextStyle(color: muted),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Text(
                      'Шаг ${_index + 1} из $count',
                      style: const TextStyle(
                        color: amber,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(value: (_index + 1) / count),
                    const SizedBox(height: 18),
                    Text(
                      _steps[_index],
                      style: Theme.of(
                        context,
                      ).textTheme.titleLarge?.copyWith(height: 1.42),
                    ),
                    if (photo != null) ...[
                      const SizedBox(height: 18),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Image.asset(
                          'assets/photos/steps/${photo.asset}',
                          height: 230,
                          fit: BoxFit.contain,
                          semanticLabel: photo.caption,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(photo.caption, style: const TextStyle(color: muted)),
                    ],
                    if (timing != null && _deadline == null) ...[
                      const SizedBox(height: 18),
                      OutlinedButton.icon(
                        onPressed: () => _startTimer(timing),
                        icon: const Icon(Icons.timer_outlined),
                        label: Text(timing.startLabel),
                      ),
                      if (timing.lower != timing.upper)
                        Text(
                          'В рецепте: ${timing.label}. Таймер на начало диапазона.',
                          style: const TextStyle(color: muted),
                        ),
                    ],
                    if (method.safetyNote?.trim().isNotEmpty == true) ...[
                      const SizedBox(height: 14),
                      ExpansionTile(
                        title: const Text('Проверка готовности и примечания'),
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                            child: Text(method.safetyNote!),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              if (_deadline != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _timerCard(context),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    OutlinedButton(
                      onPressed: _index == 0 ? null : () => _move(_index - 1),
                      child: const Text('Назад'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _index == count - 1
                            ? _close
                            : () => _move(_index + 1),
                        child: Text(
                          _index == count - 1 ? 'Завершить' : 'Следующий шаг',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
