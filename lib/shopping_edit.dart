// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

import 'domain.dart';
import 'food_art.dart';

Future<void> editShoppingProduct(
  BuildContext context,
  Planner planner,
  DateTime day,
  bool weekly, {
  ShoppingLine? line,
  String? suggestedName,
}) async {
  final manual = line == null || line.key.startsWith('manual:');
  final result = await showDialog<({String name, double? amount, String unit})>(
    context: context,
    builder: (_) => _ProductEditor(
      line: line,
      manual: manual,
      suggestedName: suggestedName,
      period: weekly
          ? 'недели (добавление на ${shortDate(day)})'
          : shortDate(day),
    ),
  );
  if (result == null || !context.mounted) return;
  if (manual) {
    final ok = planner.saveManualPurchase(
      day,
      result.name,
      result.amount,
      result.unit,
      key: line?.key,
    );
    if (!ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось сохранить продукт.')),
      );
    }
  } else {
    planner.setShoppingAdjustment(day, weekly, line, amount: result.amount);
  }
}

class _ProductEditor extends StatefulWidget {
  const _ProductEditor({
    required this.line,
    required this.manual,
    required this.period,
    this.suggestedName,
  });
  final ShoppingLine? line;
  final bool manual;
  final String period;
  final String? suggestedName;
  @override
  State<_ProductEditor> createState() => _ProductEditorState();
}

class _ProductEditorState extends State<_ProductEditor> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(
    text: widget.line?.name ?? widget.suggestedName ?? '',
  );
  late final quantityController = TextEditingController(
    text: widget.line?.amount == null ? '' : quantity(widget.line!.amount!),
  );
  late String unit = widget.line?.unit ?? 'шт';
  double? get parsed =>
      double.tryParse(quantityController.text.trim().replaceAll(',', '.'));

  @override
  void dispose() {
    name.dispose();
    quantityController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.line == null
          ? 'Добавить продукт'
          : widget.manual
          ? 'Изменить продукт'
          : widget.line!.name,
    ),
    content: Form(
      key: form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.manual)
              TextFormField(
                key: const ValueKey('manual-product-name'),
                controller: name,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Продукт'),
                validator: (s) =>
                    (s?.trim().isEmpty ?? true) ? 'Напиши название' : null,
              ),
            if (!widget.manual)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Правка только для этого ${widget.period.startsWith('недели') ? 'периода.' : 'дня.'} Рецепт и меню не меняются.',
                ),
              ),
            TextFormField(
              key: const ValueKey('manual-product-amount'),
              controller: quantityController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: widget.manual
                    ? 'Количество (необязательно)'
                    : 'Нужно купить, $unit',
              ),
              validator: (_) {
                if (widget.manual && quantityController.text.trim().isEmpty) {
                  return null;
                }
                final n = parsed;
                return n == null || !n.isFinite || n <= 0 || n > 100000
                    ? 'Введи число от 0 до 100 000'
                    : null;
              },
            ),
            if (widget.manual)
              DropdownButtonFormField<String>(
                initialValue: shoppingUnits.contains(unit) ? unit : '',
                isExpanded: true,
                items: [
                  for (final u in shoppingUnits)
                    DropdownMenuItem(
                      value: u,
                      child: Text(u.isEmpty ? 'Без единицы' : u),
                    ),
                ],
                onChanged: (v) => setState(() => unit = v ?? ''),
                decoration: const InputDecoration(
                  labelText: 'Единица измерения',
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Отмена'),
      ),
      FilledButton(
        key: const ValueKey('shopping-save-product'),
        onPressed: () {
          if (form.currentState!.validate()) {
            Navigator.pop(context, (
              name: name.text.trim(),
              amount: parsed,
              unit: unit,
            ));
          }
        },
        child: const Text('Сохранить'),
      ),
    ],
  );
}

class ShoppingItemActions extends StatelessWidget {
  const ShoppingItemActions({
    super.key,
    required this.planner,
    required this.day,
    required this.weekly,
    required this.line,
  });
  final Planner planner;
  final DateTime day;
  final bool weekly;
  final ShoppingLine line;

  @override
  Widget build(BuildContext context) {
    final manual = line.key.startsWith('manual:');
    final edited = planner.adjustedShopping(day, weekly, line);
    return PopupMenuButton<String>(
      key: ValueKey('purchase-actions-${line.key}'),
      tooltip: 'Действия: ${line.name}',
      icon: const Icon(Icons.more_horiz, color: muted),
      enabled: !planner.loadError,
      onSelected: (action) {
        switch (action) {
          case 'edit':
            editShoppingProduct(context, planner, day, weekly, line: line);
          case 'hide':
            planner.setShoppingAdjustment(day, weekly, line, hide: true);
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('${line.name} скрыто из покупок'),
                action: SnackBarAction(
                  label: 'Отменить',
                  onPressed: () =>
                      planner.restoreShoppingAdjustment(day, weekly, line),
                ),
              ),
            );
          case 'restore':
            planner.restoreShoppingAdjustment(day, weekly, line);
          case 'delete':
            planner.removeManualPurchase(line);
        }
      },
      itemBuilder: (_) => [
        if (manual || line.unit.isNotEmpty)
          PopupMenuItem(
            value: 'edit',
            child: Text(manual ? 'Изменить' : 'Изменить количество'),
          ),
        if (manual)
          const PopupMenuItem(value: 'delete', child: Text('Удалить продукт'))
        else
          const PopupMenuItem(value: 'hide', child: Text('Уже есть дома')),
        if (edited)
          const PopupMenuItem(
            value: 'restore',
            child: Text('Вернуть расчёт из рецепта'),
          ),
      ],
    );
  }
}
