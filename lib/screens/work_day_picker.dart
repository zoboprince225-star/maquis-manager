import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/app_database.dart';
import '../format.dart';
import '../providers.dart';
import '../services/work_day_service.dart';

/// Ex. « 26/11/2026 18:00 → 03:05 » ou « … → en cours »
String workDayLabel(WorkDay d) {
  final start = '${dayFr(d.openedAt)} ${hourFr(d.openedAt)}';
  final end = d.closedAt;
  if (end == null) return '$start → en cours';
  final same = dayFr(end) == dayFr(d.openedAt);
  return '$start → ${same ? hourFr(end) : '${dayFr(end)} ${hourFr(end)}'}';
}

/// Liste des journées de travail ; retourne celle qui est choisie
Future<WorkDay?> pickWorkDay(BuildContext context, WidgetRef ref) async {
  final eid = ref.read(sessionProvider)!.establishmentId;
  final days =
      await WorkDayService(ref.read(dbProvider)).recent(eid, limit: 60);
  if (!context.mounted) return null;
  if (days.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Aucune journée enregistrée.')));
    return null;
  }
  return showDialog<WorkDay>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Choisir une journée'),
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
      content: SizedBox(
        width: double.maxFinite,
        height: 380,
        child: ListView(
          children: [
            for (final d in days)
              ListTile(
                leading: Icon(
                    d.closedAt == null ? Icons.play_circle : Icons.event_available,
                    color: d.closedAt == null ? Colors.green : Colors.white54),
                title: Text(workDayLabel(d)),
                subtitle: Text(d.closedAt == null
                    ? 'Journée en cours'
                    : 'Clôturée · fond de caisse ${fcfa(d.openingCash)}'),
                onTap: () => Navigator.pop(ctx, d),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')),
      ],
    ),
  );
}
