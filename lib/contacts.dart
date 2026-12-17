// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'feedback.dart';
import 'food_art.dart';

const _contactEmail = String.fromEnvironment(
  'STASYA_CONTACT_EMAIL',
  defaultValue: feedbackEmail,
);
const _telegramChannel = String.fromEnvironment('STASYA_TELEGRAM_CHANNEL');

class ContactsPage extends StatelessWidget {
  const ContactsPage({
    super.key,
    this.email = _contactEmail,
    this.channel = _telegramChannel,
  });

  final String email, channel;

  Uri? get _telegram {
    final uri = Uri.tryParse(channel);
    return uri != null &&
            uri.scheme == 'https' &&
            uri.host == 't.me' &&
            uri.pathSegments.any((part) => part.isNotEmpty)
        ? uri
        : null;
  }

  Future<void> _open(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Object {
      // The device may not have an account or a handler for this link.
    }
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Не удалось открыть ссылку.')));
  }

  @override
  Widget build(BuildContext context) {
    final telegram = _telegram;
    return Scaffold(
      appBar: AppBar(title: const Text('Контакты')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.mail_outline, color: amber),
                    title: const Text('Почта'),
                    subtitle: Text(
                      email.isEmpty ? 'Адрес пока не указан' : email,
                    ),
                    onTap: email.isEmpty
                        ? null
                        : () => _open(
                            context,
                            Uri(scheme: 'mailto', path: email),
                          ),
                    trailing: email.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Скопировать адрес',
                            icon: const Icon(Icons.copy_outlined),
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: email),
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Адрес скопирован.'),
                                ),
                              );
                            },
                          ),
                  ),
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.send_outlined, color: amber),
                    title: const Text('Telegram-канал'),
                    subtitle: Text(
                      telegram == null
                          ? 'Ссылка появится после запуска канала'
                          : 'Рецепты и новости приложения',
                    ),
                    trailing: telegram == null
                        ? null
                        : const Icon(Icons.open_in_new),
                    onTap: telegram == null
                        ? null
                        : () => _open(context, telegram),
                  ),
                ),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.handshake_outlined, color: amber),
                    title: const Text('Партнёрство'),
                    subtitle: const Text(
                      'Предложения о сотрудничестве и рекламе можно прислать на почту.',
                    ),
                    trailing: email.isEmpty
                        ? null
                        : const Icon(Icons.chevron_right),
                    onTap: email.isEmpty
                        ? null
                        : () => _open(
                            context,
                            Uri.parse(
                              'mailto:$email?subject=${Uri.encodeComponent('Партнёрство · Стася готовит')}',
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
