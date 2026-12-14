import 'package:flutter/material.dart';
import '../format.dart';

/// Champ « Date et heure ».
/// value == null : date et heure automatiques (le moment de l'enregistrement).
class DateTimeField extends StatelessWidget {
  const DateTimeField({
    super.key,
    required this.value,
    required this.onChanged,
    this.label = 'Date et heure',
  });
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final String label;

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final start = value ?? now;
    final day = await showDatePicker(
      context: context,
      initialDate: start.isAfter(now) ? now : start,
      firstDate: DateTime(2020),
      lastDate: now,
    );
    if (day == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(start),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time == null) return;
    var picked = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (picked.isAfter(now)) picked = now;
    onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final auto = value == null;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _pick(context),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
          prefixIcon: const Icon(Icons.event),
          suffixIcon: auto
              ? null
              : IconButton(
                  tooltip: 'Remettre la date et l’heure du jour',
                  icon: const Icon(Icons.restart_alt),
                  onPressed: () => onChanged(null),
                ),
        ),
        child: Text(auto
            ? 'Maintenant · ${dateFr(DateTime.now())}'
            : dateFr(value!)),
      ),
    );
  }
}