import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/app_database.dart';
import '../format.dart';
import '../providers.dart';
import '../services/sales_admin_service.dart';
import '../services/sales_service.dart';
import '../services/work_day_service.dart';
import 'receipt_actions.dart';
import 'sale_screen.dart';
import 'exchange_screen.dart';
import 'work_day_picker.dart';

class SalesPage extends ConsumerStatefulWidget {
  const SalesPage({super.key});
  @override
  ConsumerState<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends ConsumerState<SalesPage> {
  List<SaleRow> _rows = [];
  WorkDay? _openDay; // journée actuellement ouverte
  WorkDay? _shown; // journée dont on affiche les ventes
  int? _pickedId; // journée choisie à la main

  int get _eid => ref.read(sessionProvider)!.establishmentId;

  Future<void> _reload() async {
    final svc = ref.read(salesServiceProvider);
    final wds = WorkDayService(ref.read(dbProvider));
    final open = await svc.openDay(_eid);
    WorkDay? shown;
    if (_pickedId != null) shown = await wds.byId(_pickedId!);
    shown ??= open;
    if (shown == null) {
      // Aucune journée ouverte : on garde la dernière journée clôturée
      final last = await wds.recent(_eid, limit: 1);
      if (last.isNotEmpty) shown = last.first;
    }
    final List<SaleRow> rows;
    if (shown == null) {
      final n = DateTime.now();
      rows = await svc.salesSince(_eid, DateTime(n.year, n.month, n.day));
    } else {
      final day = shown;
      rows = (await svc.salesSince(_eid, day.openedAt))
          .where((r) => r.sale.workDayId == day.id)
          .toList();
    }
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _openDay = open;
      _shown = shown;
    });
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _chooseDay() async {
    final d = await pickWorkDay(context, ref);
    if (d == null) return;
    setState(() => _pickedId = d.id == _openDay?.id ? null : d.id);
    _reload();
  }

    Future<void> _edit(SaleRow r) async {
    if (r.items.contains('× -')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Un échange ne se modifie pas : supprime-le puis refais-le.')));
      return;
    }
    await Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => SaleScreen(editSaleId: r.sale.id)));
    if (mounted) _reload();
  }

  Future<void> _delete(SaleRow r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer la vente n°${r.sale.id} ?'),
        content: Text(
            '${fcfa(r.sale.total)}\n${r.items}\n\nLe stock sera remis à jour et, si la vente était à crédit, la dette du client diminuera.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final err = await SalesAdminService(ref.read(dbProvider))
        .deleteSale(r.sale.id, ref.read(sessionProvider)!.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(err ?? 'Vente supprimée')));
    if (err == null) ref.read(dataTickProvider.notifier).state++;
  }

  String _title() {
    final d = _shown;
    if (d == null) return 'Ventes d’aujourd’hui';
    return d.id == _openDay?.id ? 'Journée en cours' : 'Journée clôturée';
  }

  String _subtitle() {
    final d = _shown;
    final count = '${_rows.length} vente(s)';
    if (d == null) return count;
    final end = d.closedAt;
    return end == null
        ? 'Depuis ${dateFr(d.openedAt)} · $count'
        : 'Du ${dateFr(d.openedAt)} au ${dateFr(end)} · $count';
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(dataTickProvider, (_, __) => _reload());
    final owner = ref.watch(sessionProvider)?.role == 'owner';
    final total = _rows.fold<int>(0, (a, r) => a + r.sale.total);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FilledButton.icon(
          onPressed: () => Navigator.push(context,
              MaterialPageRoute(builder: (_) => const SaleScreen())),
          icon: const Icon(Icons.add),
          label: const Padding(
              padding: EdgeInsets.all(12), child: Text('Nouvelle vente')),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () async {
            await Navigator.push(context,
                MaterialPageRoute(builder: (_) => const ExchangeScreen()));
            if (mounted) _reload();
          },
          icon: const Icon(Icons.swap_horiz),
          label: const Padding(
              padding: EdgeInsets.all(12), child: Text('Échange')),
        ),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: Icon(
                _shown != null && _shown!.id == _openDay?.id
                    ? Icons.play_circle
                    : Icons.event_available,
                color: _shown != null && _shown!.id == _openDay?.id
                    ? Colors.green
                    : Colors.white54),
            title: Text(_title()),
            subtitle: Text(_subtitle()),
            trailing: Text(fcfa(total),
                style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.green)),
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            TextButton.icon(
              onPressed: _chooseDay,
              icon: const Icon(Icons.calendar_month),
              label: const Text('Autre journée…'),
            ),
            if (_pickedId != null)
              TextButton.icon(
                onPressed: () {
                  setState(() => _pickedId = null);
                  _reload();
                },
                icon: const Icon(Icons.undo),
                label: const Text('Revenir à la journée en cours'),
              ),
          ],
        ),
        if (_rows.isEmpty)
          const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('Aucune vente sur cette journée.'))),
        for (final r in _rows)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
                r.sale.paymentMode == 'credit'
                    ? Icons.credit_score
                    : Icons.payments,
                color: r.sale.paymentMode == 'credit'
                    ? Colors.orange
                    : Colors.green),
            title: Text(fcfa(r.sale.total)),
            subtitle: Text(
                ''${r.items.contains('× -') ? 'ÉCHANGE · ' : ''}N°${r.sale.id} · · ${hourFr(r.sale.createdAt)} · ${r.sale.paymentMode == 'credit' ? 'Crédit' : 'Espèces'}\n${r.items}'),
            isThreeLine: true,
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                tooltip: 'Réimprimer le reçu',
                icon: const Icon(Icons.print),
                onPressed: () => printSaleReceipt(context, ref, r.sale.id),
              ),
              if (owner &&
                  r.sale.workDayId != null &&
                  r.sale.workDayId == _openDay?.id)
                PopupMenuButton<String>(
                  onSelected: (v) => v == 'edit' ? _edit(r) : _delete(r),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Modifier')),
                    PopupMenuItem(value: 'delete', child: Text('Supprimer')),
                  ],
                ),
            ]),
          ),
      ],
    );
  }
}
