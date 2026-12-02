import '../services/export_service.dart';
import '../services/export_writer.dart' show shareBytes;
import '../services/multi_export.dart';
import '../services/report_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/app_database.dart';
import '../format.dart';
import '../providers.dart';
import '../services/drink_history_service.dart';

class _Row {
  _Row.day(this.day) : event = null;
  _Row.event(this.event) : day = null;
  final DateTime? day;
  final DrinkEvent? event;
}

class DrinkHistoryScreen extends ConsumerStatefulWidget {
  const DrinkHistoryScreen({super.key, this.drinkId});
  final int? drinkId;
  @override
  ConsumerState<DrinkHistoryScreen> createState() =>
      _DrinkHistoryScreenState();
}

class _DrinkHistoryScreenState extends ConsumerState<DrinkHistoryScreen> {
  static const _periods = [
    'Aujourd’hui',
    '7 jours',
    '30 jours',
    'Tout',
    'Plage de dates',
  ];
  static const _types = [
    'Tout',
    'Entrées',
    'Ventes',
    'Pertes',
    'Ajustements',
    'Modifications',
  ];
  String _period = 'Tout';
  String _type = 'Tout';
  DateTimeRange? _custom;
  List<Drink> _drinks = [];
  int? _drinkId;
  DrinkHistory? _h;
  bool _ready = false;

  bool get _owner => ref.read(sessionProvider)?.role == 'owner';
  int get _eid => ref.read(sessionProvider)!.establishmentId;

  @override
  void initState() {
    super.initState();
    if (_owner) _init();
  }

  Future<void> _init() async {
    final drinks = await ref.read(catalogServiceProvider).drinks(_eid);
    if (!mounted) return;
    int? id = widget.drinkId;
    if (id == null || !drinks.any((d) => d.id == id)) {
      id = drinks.isEmpty ? null : drinks.first.id;
    }
    setState(() {
      _drinks = drinks;
      _drinkId = id;
      _ready = true;
    });
    await _loadHistory();
  }

  Future<void> _loadHistory() async {
    final id = _drinkId;
    if (id == null) return;
    final h = await DrinkHistoryService(ref.read(dbProvider)).load(_eid, id);
    if (!mounted) return;
    setState(() => _h = h);
  }

  (DateTime?, DateTime?) _range() {
    final n = DateTime.now();
    final tomorrow = DateTime(n.year, n.month, n.day + 1);
    switch (_period) {
      case 'Aujourd’hui':
        return (DateTime(n.year, n.month, n.day), tomorrow);
      case '7 jours':
        return (DateTime(n.year, n.month, n.day - 6), tomorrow);
      case '30 jours':
        return (DateTime(n.year, n.month, n.day - 29), tomorrow);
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
    }
  }

  bool _inType(DrinkEvent e) {
    switch (_type) {
      case 'Entrées':
        return e.kind == 'supply' || e.kind == 'initial';
      case 'Ventes':
        return e.kind == 'sale';
      case 'Pertes':
        return e.kind == 'loss';
      case 'Ajustements':
        return e.kind == 'adjust';
      case 'Modifications':
        return e.kind == 'change';
      default:
        return true;
    }
  }

  (IconData, Color) _look(String kind) {
    switch (kind) {
      case 'supply':
        return (Icons.local_shipping, Colors.green);
      case 'initial':
        return (Icons.flag, Colors.lightBlue);
      case 'sale':
        return (Icons.point_of_sale, Colors.orange);
      case 'loss':
        return (Icons.warning_amber_rounded, Colors.redAccent);
      case 'adjust':
        return (Icons.fact_check, Colors.amber);
      default:
        return (Icons.edit, Colors.purpleAccent);
    }
  }

  DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  Widget _row(String label, String value, {Color? color, bool bold = false}) {
    final style = TextStyle(
        color: color, fontWeight: bold ? FontWeight.bold : FontWeight.normal);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }

  Widget _summary(DrinkHistory h, List<DrinkEvent> inPeriod) {
    var entries = 0;
    var sold = 0;
    var lost = 0;
    var adjust = 0;
    for (final e in inPeriod) {
      switch (e.kind) {
        case 'supply':
        case 'initial':
          entries += e.qty;
        case 'sale':
          sold -= e.qty;
        case 'loss':
          lost -= e.qty;
        case 'adjust':
          adjust += e.qty;
      }
    }
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          _row('Stock actuel', '${h.stock}', bold: true),
          _row('Valeur du stock (prix d’achat)',
              fcfa(h.stock * h.drink.purchasePrice),
              color: Colors.white70),
          _row('Prix d’achat / de vente',
              '${fcfa(h.drink.purchasePrice)} / ${fcfa(h.drink.salePrice)}',
              color: Colors.white70),
          const Divider(),
          _row('Entrées sur la période', '+$entries', color: Colors.green),
          _row('Ventes', '-$sold', color: Colors.orange),
          _row('Pertes', '-$lost', color: Colors.redAccent),
          _row('Ajustements', adjust > 0 ? '+$adjust' : '$adjust',
              color: Colors.amber),
        ]),
      ),
    );
  }

  Widget _tile(DrinkEvent e) {
    final look = _look(e.kind);
    if (e.kind == 'change') {
      return ListTile(
        leading: Icon(look.$1, color: look.$2),
        title: Text(e.label),
        subtitle: Text('${hourFr(e.at)} · ${e.user}\n${e.detail}',
            maxLines: 4, overflow: TextOverflow.ellipsis),
        isThreeLine: true,
      );
    }
    final extra = [
      if (e.detail.isNotEmpty) e.detail,
      if (e.kind == 'supply' && e.cost > 0) 'Coût unitaire ${fcfa(e.cost)}',
    ].join('\n');
    return ListTile(
      leading: Icon(look.$1, color: look.$2),
      title: Text(e.label),
      subtitle: Text(
          '${hourFr(e.at)}${e.user.isEmpty ? '' : ' · ${e.user}'}${extra.isEmpty ? '' : '\n$extra'}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis),
      isThreeLine: extra.isNotEmpty,
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(e.qty > 0 ? '+${e.qty}' : '${e.qty}',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.bold, color: look.$2)),
          Text('Stock ${e.stockAfter ?? ''}',
              style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ],
      ),
    );
  }

    String _periodLabel() {
    final (from, to) = _range();
    if (from == null || to == null) return 'toute la période';
    final last = DateTime(to.year, to.month, to.day - 1);
    return from == last ? dayFr(from) : 'du ${dayFr(from)} au ${dayFr(last)}';
  }

  Future<void> _export() async {
    final h = _h;
    if (h == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final (from, to) = _range();
    final events = h.events
        .where((e) =>
            (from == null || !e.at.isBefore(from)) &&
            (to == null || e.at.isBefore(to)) &&
            _inType(e))
        .toList();
    if (events.isEmpty) {
      messenger.showSnackBar(
          const SnackBar(content: Text('Aucun mouvement à exporter.')));
      return;
    }
    final fmt = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Exporter l’historique'),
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
          '${h.drink.name} · ${_periodLabel()}${_type == 'Tout' ? '' : ' · $_type'}';
      final table = ExportTable(
        title: 'Historique de la boisson $label',
        slug: 'historique',
        headers: [
          'Date', 'Heure', 'Type', 'Détail', 'Par', 'Quantité', 'Stock après',
          'Coût unitaire (FCFA)'
        ],
        rows: <List<Object>>[
          for (final e in events)
            <Object>[
              dayFr(e.at),
              hourFr(e.at),
              e.label,
              e.detail,
              e.user,
              e.kind == 'change' ? '' : e.qty,
              e.stockAfter ?? '',
              e.kind == 'supply' ? e.cost : '',
            ],
        ],
        moneyCols: {7},
      );
      final n = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final base = 'maquis_historique_${n.year}${two(n.month)}${two(n.day)}';
      final subtitle =
          '$label · stock actuel ${h.stock} · valeur ${fcfa(h.stock * h.drink.purchasePrice)}';
      if (fmt == 'pdf') {
        await shareBytes(await pdfMulti([table], est, subtitle), '$base.pdf',
            'application/pdf', table.title);
      } else {
        await shareBytes(
            xlsxMulti([table], ['Historique']),
            '$base.xlsx',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            table.title);
      }
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Erreur d’export : $e')));
    }
  }
  @override
  Widget build(BuildContext context) {
    if (!_owner) {
      return Scaffold(
        appBar: AppBar(title: const Text('Historique des boissons')),
        body: const Center(child: Text('Réservé au propriétaire.')),
      );
    }
    ref.listen<int>(dataTickProvider, (_, __) => _loadHistory());
    final h = _h;
    final (from, to) = _range();
    final inPeriod = h == null
        ? <DrinkEvent>[]
        : h.events
            .where((e) =>
                (from == null || !e.at.isBefore(from)) &&
                (to == null || e.at.isBefore(to)))
            .toList();
    final shown = inPeriod.where(_inType).toList().reversed.toList();
    final rows = <_Row>[];
    DateTime? cur;
    for (final e in shown) {
      final d = _day(e.at);
      if (d != cur) {
        cur = d;
        rows.add(_Row.day(d));
      }
      rows.add(_Row.event(e));
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historique des boissons'),
        actions: [
          IconButton(
            tooltip: 'Exporter (Excel, PDF)',
            icon: const Icon(Icons.file_download),
            onPressed: _h == null ? null : _export,
          ),
        ],
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : _drinks.isEmpty
              ? const Center(child: Text('Aucune boisson dans le catalogue.'))
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                      child: DropdownButtonFormField<int>(
                        value: _drinkId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Boisson'),
                        items: [
                          for (final d in _drinks)
                            DropdownMenuItem(value: d.id, child: Text(d.name)),
                        ],
                        onChanged: (v) {
                          setState(() {
                            _drinkId = v;
                            _h = null;
                          });
                          _loadHistory();
                        },
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
                      child: Row(children: [
                        for (final p in _periods)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(p),
                              selected: _period == p,
                              onSelected: (_) {
                                if (p == 'Plage de dates') {
                                  _pickRange();
                                } else {
                                  setState(() => _period = p);
                                }
                              },
                            ),
                          ),
                      ]),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                      child: Row(children: [
                        for (final t in _types)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(t),
                              selected: _type == t,
                              onSelected: (_) => setState(() => _type = t),
                            ),
                          ),
                      ]),
                    ),
                    Expanded(
                      child: h == null
                          ? const Center(child: CircularProgressIndicator())
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 24),
                              itemCount: rows.length + 2,
                              itemBuilder: (context, i) {
                                if (i == 0) return _summary(h, inPeriod);
                                if (rows.isEmpty) {
                                  return const Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Center(
                                        child: Text(
                                            'Aucun mouvement sur cette période.')),
                                  );
                                }
                                if (i == rows.length + 1) {
                                  return const SizedBox.shrink();
                                }
                                final r = rows[i - 1];
                                if (r.day != null) {
                                  return Container(
                                    margin: const EdgeInsets.only(top: 8),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 12, vertical: 8),
                                    color: Colors.white10,
                                    child: Text(dayFr(r.day!),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold)),
                                  );
                                }
                                return _tile(r.event!);
                              },
                            ),
                    ),
                  ],
                ),
    );
  }
}
