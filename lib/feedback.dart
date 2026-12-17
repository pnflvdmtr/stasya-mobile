// ignore_for_file: deprecated_member_use
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'food_art.dart';

const feedbackEmail = String.fromEnvironment('STASYA_FEEDBACK_EMAIL');
const feedbackEndpoint = String.fromEnvironment('STASYA_FEEDBACK_URL');
const feedbackAccess = String.fromEnvironment('STASYA_FEEDBACK_ACCESS');
const feedbackBuild = String.fromEnvironment(
  'STASYA_BUILD',
  defaultValue: 'локальная сборка',
);

enum FeedbackKind { recipe, bug }

({String subject, String body}) feedbackLetter({
  required FeedbackKind kind,
  required String title,
  required String details,
  required String build,
  required String platform,
}) => (
  subject:
      '[Стася готовит] ${kind == FeedbackKind.recipe ? 'Рецепт: ' : 'Баг: '}${title.trim().replaceAll(RegExp(r'[\r\n]+'), ' ')}',
  body: [
    kind == FeedbackKind.recipe ? 'Идея рецепта' : 'Ошибка в приложении',
    title.trim(),
    '',
    if (details.trim().isNotEmpty) details.trim(),
    '',
    'Сборка: $build · $platform',
  ].join('\r\n'),
);

class FeedbackPage extends StatefulWidget {
  const FeedbackPage({
    super.key,
    required this.prefs,
    this.recipient = feedbackEmail,
    this.endpoint = feedbackEndpoint,
    this.access = feedbackAccess,
    this.onContacts,
  });
  final SharedPreferences prefs;
  final String recipient, endpoint, access;
  final VoidCallback? onContacts;

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  late final TextEditingController title;
  late final TextEditingController details;
  late FeedbackKind kind;
  final form = GlobalKey<FormState>();
  bool opening = false;
  static const prefix = 'stasya-feedback-v1.';
  static const mail = MethodChannel('stasya/feedback');

  @override
  void initState() {
    super.initState();
    kind = widget.prefs.getString('${prefix}kind') == 'bug'
        ? FeedbackKind.bug
        : FeedbackKind.recipe;
    title = TextEditingController(
      text: widget.prefs.getString('${prefix}title'),
    );
    details = TextEditingController(
      text: widget.prefs.getString('${prefix}details'),
    );
  }

  @override
  void dispose() {
    title.dispose();
    details.dispose();
    super.dispose();
  }

  void hint(String value) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(value)));

  ({String subject, String body})? prepare() {
    if (!form.currentState!.validate()) return null;
    return feedbackLetter(
      kind: kind,
      title: title.text,
      details: details.text,
      build: feedbackBuild,
      platform: kIsWeb ? 'браузер' : defaultTargetPlatform.name,
    );
  }

  Future<void> sendFeedback() async {
    final letter = prepare();
    if (letter == null || opening) return;
    if (widget.endpoint.isEmpty || widget.access.isEmpty) {
      hint('Сервер отзывов пока не подключён. Черновик сохранён.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() => opening = true);
    try {
      if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) {
        if (mounted) {
          hint(
            'Отправка доступна на iPhone. Здесь можно скопировать черновик.',
          );
        }
        return;
      }
      final fingerprint = jsonEncode([
        kind.name,
        title.text.trim(),
        details.text.trim(),
      ]);
      var requestID = widget.prefs.getString('${prefix}request');
      if (requestID == null ||
          widget.prefs.getString('${prefix}fingerprint') != fingerprint) {
        final random = Random.secure();
        requestID = List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
        await widget.prefs.setString('${prefix}request', requestID);
        await widget.prefs.setString('${prefix}fingerprint', fingerprint);
      }
      final status = await mail.invokeMethod<String>('relay', {
        'url': widget.endpoint,
        'body': jsonEncode({
          'id': requestID,
          'key': widget.access,
          'kind': kind.name,
          'title': title.text.trim(),
          'details': details.text.trim(),
          'build': feedbackBuild == 'локальная сборка'
              ? 'local'
              : feedbackBuild,
        }),
      });
      if (!mounted) return;
      switch (status) {
        case 'queued':
          await clear();
          if (mounted) hint('Отзыв передан на отправку.');
        case 'limit':
          hint('Дневной лимит отправки исчерпан. Черновик сохранён.');
        case 'network':
          hint('Нет связи с сервером. Черновик сохранён.');
        case 'unconfigured' || 'unauthorized':
          hint(
            'Сервер отзывов ещё не настроен для этой сборки. Черновик сохранён.',
          );
        default:
          hint('Отправка не подтверждена. Попробуй снова: черновик сохранён.');
      }
    } catch (_) {
      if (mounted) hint('Не получилось отправить отзыв. Черновик сохранён.');
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Future<void> copy() async {
    final letter = prepare();
    if (letter == null) return;
    try {
      await Clipboard.setData(
        ClipboardData(
          text: [
            if (widget.recipient.isNotEmpty) 'Кому: ${widget.recipient}',
            letter.subject,
            '',
            letter.body,
          ].join('\n'),
        ),
      );
      if (mounted) hint('Письмо скопировано. Оно ещё не отправлено.');
    } catch (_) {
      if (mounted) hint('Не получилось скопировать письмо.');
    }
  }

  Future<void> clear() async {
    title.clear();
    details.clear();
    await widget.prefs.remove('${prefix}title');
    await widget.prefs.remove('${prefix}details');
    await widget.prefs.remove('${prefix}request');
    await widget.prefs.remove('${prefix}fingerprint');
  }

  @override
  Widget build(BuildContext context) => Form(
    key: form,
    child: ListView(
      padding: const EdgeInsets.all(16),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        Text(
          'Обратная связь',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Предложи блюдо или расскажи, что не сработало.',
          style: TextStyle(color: muted),
        ),
        if (widget.onContacts case final VoidCallback openContacts) ...[
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const ValueKey('feedback-contacts'),
            onPressed: openContacts,
            style: FilledButton.styleFrom(
              backgroundColor: amber,
              foregroundColor: ink,
              minimumSize: const Size.fromHeight(54),
              textStyle: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            icon: const Icon(Icons.contact_mail_outlined),
            label: const Text('Контакты'),
          ),
          const SizedBox(height: 6),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          children: [
            for (final (option, label) in [
              (FeedbackKind.recipe, 'Хочу рецепт'),
              (FeedbackKind.bug, 'Нашёл баг'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: kind == option,
                onSelected: (_) async {
                  setState(() => kind = option);
                  await widget.prefs.setString('${prefix}kind', option.name);
                },
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextFormField(
          key: const ValueKey('feedback-title'),
          controller: title,
          maxLength: 100,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: kind == FeedbackKind.recipe
                ? 'Какое блюдо?'
                : 'Что сломалось?',
          ),
          onChanged: (v) => widget.prefs.setString('${prefix}title', v),
          validator: (value) =>
              (value ?? '').trim().isEmpty ? 'Заполни это поле' : null,
        ),
        const SizedBox(height: 6),
        TextFormField(
          key: const ValueKey('feedback-details'),
          controller: details,
          minLines: 4,
          maxLines: 7,
          maxLength: 900,
          decoration: InputDecoration(
            labelText: kind == FeedbackKind.recipe
                ? 'Детали (необязательно)'
                : 'Где случилось и как повторить?',
            alignLabelWithHint: true,
          ),
          onChanged: (v) => widget.prefs.setString('${prefix}details', v),
        ),
        const SizedBox(height: 6),
        if (widget.recipient.isNotEmpty)
          Text(
            'Кому: ${widget.recipient}',
            style: const TextStyle(color: muted),
          ),
        const Text(
          'Отправляется только текст этого отзыва и версия приложения. Почтовый аккаунт на iPhone не нужен.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          key: const ValueKey('feedback-open-mail'),
          onPressed: opening ? null : sendFeedback,
          icon: const Icon(Icons.mail_outline),
          label: const Text('Отправить'),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: copy,
              icon: const Icon(Icons.copy_outlined),
              label: const Text('Копировать'),
            ),
            TextButton(
              onPressed: clear,
              child: const Text('Очистить черновик'),
            ),
          ],
        ),
      ],
    ),
  );
}
