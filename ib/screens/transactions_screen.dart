import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../format.dart';
import '../providers.dart';
import '../services/export_service.dart';
import '../services/export_writer.dart' show shareBytes;
import '../services/journal_service.dart';
import '../services/multi_export.dart';
import '../services/report_service.dart';

class _Line {
  _Line.header(this.day, this.net, this.end) : entry = null;
  _Line.entry(this.entry)
      : day = null,
        net = 0,
        end = 0;
  final DateTime? day;
  final int net;
  final int end;
  final JournalEntry? entry;
}

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});
  @override
  ConsumerState<TransactionsScreen> createState() =>
      _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  static const _keys = [
    'Aujourd’hui',
    'Semaine',
    'Mois',
    'Année',
    'Une date',
    'Plage de dates',
  ];
  String _key = 'Aujourd’hui';
  DateTime? _date;
  DateTimeRange? _custom;
  JournalData? _data;

  bool get _owner => ref.read(sessionProvider)?.role == 'owner';
  int get _eid => ref.read(sessionProvider)!.establishmentId;

  (DateTime, DateTime) _range() {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final tomorrow = DateTime(n.year, n.month, n.day + 1);
    switch (_key) {
      case 'Semaine':
        return (DateTime(n.year, n.month, n.day - (n.weekday - 1)), tomorrow);
      case 'Mois':
        return (DateTime(n.year, n.month, 1), tomorrow);
      case 'Année':
        return (DateTime(n.year, 1, 1), tomorrow);
      case 'Une date':
        final d = _date ?? today;
        return (
          DateTime(d.year, d.month, d.day),
          DateTime(d.year, d.month, d.day + 1)
        );
      case 'Plage de dates':
        final c = _custom;
        if (c == null) return (today, tomorrow);
        return (
          DateTime(c.start.year, c.start.month, c.start.day),
          DateTime(c.end.year, c.end.month, c.end.day + 1)
        );
      default:
        return (today, tomorrow);
    }
  }

  String _label() {
    final (from, to) = _range();
    final last = DateTime(to.year, to.month, to.day - 1);
    return from == last
        ? dayFr(from)
        : 'du ${dayFr(from)} au ${dayFr(last)}';
  }

  String _finalLabel() {
    final (_, to) = _range();
    return to.isAfter(DateTime.now()) ? 'Solde actuel' : 'Solde final';
  }

  Future<void> _reload() async {
    if (!_owner) return;
    final (from, to) = _range();
    final d = await JournalService(ref.read(dbProvider)).load(_eid, from, to);
    if (!mounted) return;
    setState(() => _data = d);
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
        _key = 'Une date';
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
        _key = 'Plage de dates';
      });
      _reload();
    }
  }

  DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  List<_Line> _lines(JournalData d, bool multi) {
    final net = <DateTime, int>{};
    final end = <DateTime, int>{};
    for (final e in d.entries) {
      final k = _day(e.at);
      net[k] = (net[k] ?? 0) + e.effect;
      end[k] = e.balance;
    }
    final out = <_Line>[];
    DateTime? current;
    for (final e in d.entries) {
      final k = _day(e.at);
      if (multi && k != current) {
        current = k;
        out.add(_Line.header(k, net[k]!, end[k]!));
      }
      out.add(_Line.entry(e));
    }
    return out;
  }

  String _signed(int v) => v > 0 ? '+${fcfa(v)}' : fcfa(v);

  (IconData, Color) _look(String kind) {
    switch (kind) {
      case 'sale_cash':
        return (Icons.payments, Colors.green);
      case 'sale_credit':
        return (Icons.credit_score, Colors.orange);
      case 'payment':
        return (Icons.price_check, Colors.green);
      case 'exp_cash':
        return (Icons.arrow_circle_down, Colors.redAccent);
      default:
        return (Icons.arrow_circle_down, Colors.white38);
    }
  }

  Widget _row(String label, int value,
      {Color? color, bool bold = false, bool signed = false}) {
    final style = TextStyle(
        color: color, fontWeight: bold ? FontWeight.bold : FontWeight.normal);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: style)),
          Text(signed ? _signed(value) : fcfa(value), style: style),
        ],
      ),
    );
  }

  Widget _summary(JournalData d) {
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          _row('Solde initial', d.initial, bold: true),
          const Divider(),
          _row('Ventes en espèces', d.salesCash,
              color: Colors.green, signed: true),
          _row('Crédits encaissés', d.payments,
              color: Colors.green, signed: true),
          _row('Dépenses de caisse', -d.expCash,
              color: Colors.redAccent, signed: true),
          const Divider(),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(_finalLabel(),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold)),
                Text(fcfa(d.finalBalance),
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: d.finalBalance >= 0
                            ? Colors.greenAccent
                            : Colors.redAccent)),
              ],
            ),
          ),
          const Divider(),
          _row('Ventes à crédit (sans effet sur la caisse)', d.salesCredit,
              color: Colors.orange),
          _row('Dépenses hors caisse (sans effet)', d.expOff,
              color: Colors.white54),
        ]),
      ),
    );
  }

  Widget _header(_Line l) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.white10,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(dayFr(l.day!),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('${_signed(l.net)} · solde ${fcfa(l.end)}',
              style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  Widget _tile(JournalEntry e) {
    final look = _look(e.kind);
    final noEffect = e.effect == 0;
    return ListTile(
      leading: Icon(look.$1, color: look.$2),
      title: Text(e.label),
      subtitle: Text('${hourFr(e.at)} · ${e.user}\n${e.detail}',
          maxLines: 3, overflow: TextOverflow.ellipsis),
      isThreeLine: true,
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(noEffect ? fcfa(e.amount) : _signed(e.effect),
              style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: noEffect ? Colors.white54 : look.$2)),
          Text('Solde ${fcfa(e.balance)}',
              style: const TextStyle(fontSize: 11, color: Colors.white54)),
        ],
      ),
    );
  }

  ExportTable _table(JournalData d) {
    final (from, _) = _range();
    final rows = <List<Object>>[
      [dayFr(from), '', 'Solde initial', '', '', '', '', d.initial],
      for (final e in d.entries)
        [
          dayFr(e.at),
          hourFr(e.at),
          e.label,
          e.detail,
          e.user,
          e.amount,
          e.effect,
          e.balance
        ],
    ];
    return ExportTable(
      title: 'Journal des transactions ${_label()}',
      slug: 'journal',
      headers: [
        'Date', 'Heure', 'Type', 'Détail', 'Par', 'Montant (FCFA)',
        'Effet caisse (FCFA)', 'Solde (FCFA)'
      ],
      rows: rows,
      moneyCols: {5, 6, 7},
      totalRow: [
        '', '', _finalLabel(), '', '', '', d.inflow - d.outflow, d.finalBalance
      ],
    );
  }

  Future<void> _export() async {
    final d = _data;
    if (d == null) return;
    final fmt = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Exporter le journal'),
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
    final messenger = ScaffoldMessenger.of(context);
    try {
      final est =
          await ReportService(ref.read(dbProvider)).establishmentName(_eid);
      final table = _table(d);
      final n = DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      final base = 'maquis_journal_${n.year}${two(n.month)}${two(n.day)}';
      if (fmt == 'pdf') {
        await shareBytes(await pdfMulti([table], est, _label()), '$base.pdf',
            'application/pdf', table.title);
      } else {
        await shareBytes(
            xlsxMulti([table], ['Journal']),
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
        appBar: AppBar(title: const Text('Journal des transactions')),
        body: const Center(child: Text('Réservé au propriétaire.')),
      );
    }
    ref.listen<int>(dataTickProvider, (_, __) => _reload());
    final (from, to) = _range();
    final multi = to.difference(from).inDays > 1;
    final d = _data;
    final lines = d == null ? <_Line>[] : _lines(d, multi);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Journal des transactions'),
        actions: [
          IconButton(
            tooltip: 'Exporter (Excel, PDF)',
            icon: const Icon(Icons.file_download),
            onPressed: d == null ? null : _export,
          ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Row(children: [
              for (final k in _keys)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    avatar: k == 'Une date' || k == 'Plage de dates'
                        ? const Icon(Icons.calendar_month, size: 16)
                        : null,
                    label: Text(k),
                    selected: _key == k,
                    onSelected: (_) {
                      if (k == 'Une date') {
                        _pickDate();
                      } else if (k == 'Plage de dates') {
                        _pickRange();
                      } else {
                        setState(() => _key = k);
                        _reload();
                      }
                    },
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child:
                  Text(_label(), style: const TextStyle(color: Colors.white70)),
            ),
          ),
          Expanded(
            child: d == null
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: lines.length + 2,
                    itemBuilder: (context, i) {
                      if (i == 0) return _summary(d);
                      if (i == lines.length + 1) {
                        return const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text(
                            'Le solde cumule les mouvements d’espèces à partir du fond de caisse de la période. Les ventes à crédit et les dépenses hors caisse n’y changent rien.',
                            style:
                                TextStyle(fontSize: 11, color: Colors.white54),
                          ),
                        );
                      }
                      final l = lines[i - 1];
                      return l.entry == null ? _header(l) : _tile(l.entry!);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
