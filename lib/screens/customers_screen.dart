import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../format.dart';
import '../providers.dart';
import '../services/credit_service.dart';
import '../services/export_service.dart';
import '../services/export_writer.dart' show shareBytes;
import '../services/multi_export.dart';
import '../services/report_service.dart';

/// Retourne l'identifiant du client créé (ou null)
Future<int?> showCustomerForm(BuildContext context, WidgetRef ref) {
  final name = TextEditingController();
  final phone = TextEditingController();
  String? err;
  return showDialog<int>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setD) => AlertDialog(
        title: const Text('Nouveau client'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nom')),
          TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration:
                  const InputDecoration(labelText: 'Téléphone (facultatif)')),
          if (err != null)
            Text(err!, style: const TextStyle(color: Colors.redAccent)),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler')),
          FilledButton(
            onPressed: () async {
              final r = await ref.read(salesServiceProvider).addCustomer(
                  ref.read(sessionProvider)!.establishmentId,
                  name.text,
                  phone.text);
              if (r.$2 != null) {
                setD(() => err = r.$2);
              } else if (ctx.mounted) {
                Navigator.pop(ctx, r.$1);
              }
            },
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    ),
  );
}

class CustomersScreen extends ConsumerStatefulWidget {
  const CustomersScreen({super.key});
  @override
  ConsumerState<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends ConsumerState<CustomersScreen> {
  static const _periods = [
    'Tout',
    'Aujourd’hui',
    '7 jours',
    'Ce mois',
    'Année',
    'Une date',
    'Plage de dates',
  ];
  static const _statuses = ['Tous', 'Non soldé', 'Soldé'];

  String _period = 'Tout';
  String _status = 'Tous';
  DateTime? _date;
  DateTimeRange? _custom;
  CreditReport? _r;

  bool get _owner => ref.read(sessionProvider)?.role == 'owner';
  int get _eid => ref.read(sessionProvider)!.establishmentId;

  (DateTime?, DateTime?) _range() {
    final n = DateTime.now();
    final tomorrow = DateTime(n.year, n.month, n.day + 1);
    switch (_period) {
      case 'Aujourd’hui':
        return (DateTime(n.year, n.month, n.day), tomorrow);
      case '7 jours':
        return (DateTime(n.year, n.month, n.day - 6), tomorrow);
      case 'Ce mois':
        return (DateTime(n.year, n.month, 1), tomorrow);
      case 'Année':
        return (DateTime(n.year, 1, 1), tomorrow);
      case 'Une date':
        final d = _date ?? n;
        return (
          DateTime(d.year, d.month, d.day),
          DateTime(d.year, d.month, d.day + 1)
        );
      case 'Plage de dates':
        final c = _custom;
        if (c == null) return (null, null);
        return (
          DateTime(c.start.year, c.start.month, c.start.day),
          DateTime(c.end.year, c.end.month, c.end.day + 1)
        );
      default:
        return (null, null);
    }
  }

  String _periodLabel() {
    final (from, to) = _range();
    if (from == null || to == null) return 'toute la période';
    final last = DateTime(to.year, to.month, to.day - 1);
    return from == last ? dayFr(from) : 'du ${dayFr(from)} au ${dayFr(last)}';
  }

  List<CreditRow> get _shown => (_r?.rows ?? <CreditRow>[])
      .where((r) =>
          _status == 'Tous' || (_status == 'Soldé' ? r.settled : !r.settled))
      .toList();

  Future<void> _reload() async {
    final (from, to) = _range();
    final r = await CreditService(ref.read(dbProvider)).load(_eid, from, to);
    if (!mounted) return;
    setState(() => _r = r);
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _pickDate() async {
    final n = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _date ?? n,
      firstDate: DateTime(2020),
      lastDate: n,
    );
    if (d != null) {
      setState(() {
        _date = d;
        _period = 'Une date';
      });
      _reload();
    }
  }

  Future<void> _pickRange() async {
    final n = DateTime.now();
    final r = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: n,
      initialDateRange: _custom,
    );
    if (r != null) {
      setState(() {
        _custom = r;
        _period = 'Plage de dates';
      });
      _reload();
    }
  }

  Future<void> _pay(CreditRow b) async {
    final c = TextEditingController(text: '${b.owed}');
    String? err;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Paiement de ${b.customer.name}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('Dette actuelle : ${fcfa(b.owed)}'),
            TextField(
              controller: c,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(labelText: 'Montant payé'),
            ),
            if (err != null)
              Text(err!, style: const TextStyle(color: Colors.redAccent)),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Annuler')),
            FilledButton(
              onPressed: () async {
                final u = ref.read(sessionProvider)!;
                final e = await ref.read(salesServiceProvider).addPayment(
                      eid: u.establishmentId,
                      userId: u.id,
                      customerId: b.customer.id,
                      amount: int.tryParse(c.text) ?? 0,
                    );
                if (e != null) {
                  setD(() => err = e);
                } else {
                  ref.read(dataTickProvider.notifier).state++;
                  if (ctx.mounted) Navigator.pop(ctx);
                }
              },
              child: const Text('Encaisser'),
            ),
          ],
        ),
      ),
    );
    _reload();
  }

  Future<void> _export() async {
    final r = _r;
    final shown = _shown;
    if (r == null) return;
    final messenger = ScaffoldMessenger.of(context);
    if (shown.isEmpty) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Aucun crédit à exporter.')));
      return;
    }
    final fmt = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Exporter les crédits clients'),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'xlsx'),
              child: const Text('Excel (.xlsx)')),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, 'pdf'),
              child: const Text('PDF')),
        ],
      ),
    );
    if (fmt == null || !mounted) return;
    try {
      final est =
          await ReportService(ref.read(dbProvider)).establishmentName(_eid);
      final label =
          '${_periodLabel()}${_status == 'Tous' ? '' : ' · $_status'}';
      final ids = {for (final x in shown) x.customer.id};
      final ops = r.ops.where((o) => ids.contains(o.customerId)).toList();
      var granted = 0;
      var paid = 0;
      var owed = 0;
      final clientRows = <List<Object>>[];
      for (final x in shown) {
        granted += x.granted;
        paid += x.paid;
        owed += x.owed;
        clientRows.add([
          x.customer.name,
          x.customer.phone ?? '',
          x.granted,
          x.paid,
          x.owed,
          x.settled ? 'Soldé' : 'Non soldé',
        ]);
      }
      final clients = ExportTable(
        title: 'Crédits clients $label',
        slug: 'credits',
        headers: [
          'Client', 'Téléphone', 'Crédits accordés (FCFA)', 'Payé (FCFA)',
          'Reste dû (FCFA)', 'Statut'
        ],
        rows: clientRows,
        moneyCols: {2, 3, 4},
        totalRow: ['TOTAL', '', granted, paid, owed, ''],
      );
      final operations = ExportTable(
        title: 'Opérations $label',
        slug: 'operations',
        headers: [
          'Date', 'Heure', 'Client', 'Type', 'Détail', 'Par', 'Montant (FCFA)'
        ],
        rows: [
          for (final o in ops)
            <Object>[
              dayFr(o.at),
              hourFr(o.at),
              o.customer,
              o.kind,
              o.detail,
              o.user,
              o.amount,
            ],
        ],
        moneyCols: {6},
      );
      final n = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final base = 'maquis_credits_${n.year}${two(n.month)}${two(n.day)}';
      if (fmt == 'pdf') {
        await shareBytes(
            await pdfMulti([clients, operations], est, label),
            '$base.pdf',
            'application/pdf',
            'Crédits clients');
      } else {
        await shareBytes(
            xlsxMulti([clients, operations], ['Clients', 'Opérations']),
            '$base.xlsx',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'Crédits clients');
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Erreur d’export : $e')));
    }
  }

  Widget _row(String label, int value, {Color? color, bool bold = false}) {
    final style = TextStyle(
        color: color, fontWeight: bold ? FontWeight.bold : FontWeight.normal);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: style)),
          Text(fcfa(value), style: style),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(dataTickProvider, (_, __) => _reload());
    final r = _r;
    final shown = _shown;
    final owed = shown.fold<int>(0, (a, x) => a + x.owed);
    final granted = shown.fold<int>(0, (a, x) => a + x.granted);
    final paid = shown.fold<int>(0, (a, x) => a + x.paid);
    final filtered = _period != 'Tout';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Crédits clients'),
        actions: [
          if (_owner)
            IconButton(
              tooltip: 'Exporter (Excel, PDF)',
              icon: const Icon(Icons.file_download),
              onPressed: r == null ? null : _export,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.person_add),
        label: const Text('Client'),
        onPressed: () async {
          await showCustomerForm(context, ref);
          _reload();
        },
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(children: [
              for (final p in _periods)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: p == 'Une date' || p == 'Plage de dates'
                        ? const Icon(Icons.calendar_month, size: 16)
                        : null,
                    label: Text(p),
                    selected: _period == p,
                    onSelected: (_) {
                      if (p == 'Une date') {
                        _pickDate();
                      } else if (p == 'Plage de dates') {
                        _pickRange();
                      } else {
                        setState(() => _period = p);
                        _reload();
                      }
                    },
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(children: [
              for (final s in _statuses)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(s),
                    selected: _status == s,
                    onSelected: (_) => setState(() => _status = s),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_periodLabel(),
                  style: const TextStyle(color: Colors.white70)),
            ),
          ),
          Expanded(
            child: r == null
                ? const Center(child: CircularProgressIndicator())
                : shown.isEmpty
                    ? const Center(
                        child: Text('Aucun client pour ces filtres.'))
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 90),
                        children: [
                          Card(
                            margin: const EdgeInsets.all(12),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(children: [
                                _row(
                                    filtered
                                        ? 'Crédits accordés (période)'
                                        : 'Crédits accordés',
                                    granted),
                                _row(
                                    filtered
                                        ? 'Payé (période)'
                                        : 'Payé',
                                    paid,
                                    color: Colors.green),
                                const Divider(),
                                _row('Reste dû (total actuel)', owed,
                                    color: Colors.orange, bold: true),
                              ]),
                            ),
                          ),
                          for (final x in shown)
                            ListTile(
                              title: Text(x.customer.name),
                              subtitle: Text([
                                if (x.customer.phone != null) x.customer.phone!,
                                'Crédit ${fcfa(x.granted)} · Payé ${fcfa(x.paid)}',
                              ].join('\n')),
                              isThreeLine: x.customer.phone != null,
                              trailing: x.settled
                                  ? const Text('Soldé',
                                      style: TextStyle(color: Colors.green))
                                  : Text(fcfa(x.owed),
                                      style: const TextStyle(
                                          color: Colors.redAccent,
                                          fontWeight: FontWeight.bold)),
                              onTap: x.settled ? null : () => _pay(x),
                            ),
                        ],
                      ),
          ),
        ],
      ),
    );
  }
}
