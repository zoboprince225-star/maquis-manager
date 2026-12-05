import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../database/app_database.dart';
import '../format.dart';
import '../providers.dart';
import '../services/history_service.dart';
import '../services/sales_service.dart';
import '../services/work_day_service.dart';
import 'history_export.dart';
import 'receipt_actions.dart';
import 'work_day_picker.dart';

class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});
  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  static const _keys = [
    'Aujourd’hui',
    'Journée de travail',
    'Hier',
    '7 jours',
    'Ce mois',
    'Mois dernier',
    'Une date',
    'Plage de dates',
  ];
  String _key = 'Aujourd’hui';
  DateTime? _date;
  DateTimeRange? _custom;
  WorkDay? _workDay;
  int _userSel = 0; // 0 = tous
  HistoryData? _data;

  User get _me => ref.read(sessionProvider)!;
  bool get _owner => _me.role == 'owner';
  int get _eid => _me.establishmentId;

  (DateTime, DateTime) _range() {
    final n = DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    final tomorrow = DateTime(n.year, n.month, n.day + 1);
    switch (_key) {
      case 'Journée de travail':
        final w = _workDay;
        if (w == null) return (today, tomorrow);
        return (
          w.openedAt,
          w.closedAt ?? DateTime.now().add(const Duration(minutes: 1))
        );
      case 'Hier':
        return (DateTime(n.year, n.month, n.day - 1), today);
      case '7 jours':
        return (DateTime(n.year, n.month, n.day - 6), tomorrow);
      case 'Ce mois':
        return (DateTime(n.year, n.month, 1), tomorrow);
      case 'Mois dernier':
        return (DateTime(n.year, n.month - 1, 1), DateTime(n.year, n.month, 1));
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
    final w = _workDay;
    if (_key == 'Journée de travail' && w != null) {
      final end = w.closedAt;
      return 'journée du ${dateFr(w.openedAt)} ${end == null ? '(en cours)' : 'au ${dateFr(end)}'}';
    }
    final (from, to) = _range();
    final last = DateTime(to.year, to.month, to.day - 1);
    return from == last
        ? dayFr(from)
        : 'du ${dayFr(from)} au ${dayFr(last)}';
  }

  Future<void> _reload() async {
    if (_workDay != null) {
      _workDay = await WorkDayService(ref.read(dbProvider))
              .byId(_workDay!.id) ??
          _workDay;
    }
    final (from, to) = _range();
    final uid = _owner ? (_userSel == 0 ? null : _userSel) : _me.id;
    final d = await HistoryService(ref.read(dbProvider))
        .load(_eid, from, to, userId: uid);
    if (!mounted) return;
    setState(() => _data = d);
  }

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _pickWorkDay() async {
    final d = await pickWorkDay(context, ref);
    if (d != null) {
      setState(() {
        _workDay = d;
        _key = 'Journée de travail';
      });
      _reload();
    }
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

  /// Insère un titre « jour + total » quand la période couvre plusieurs jours
  List<Widget> _grouped<T>(
    List<T> items,
    DateTime Function(T) at,
    int Function(T) amount,
    Widget Function(T) tile,
    bool multi,
  ) {
    final totals = <DateTime, int>{};
    for (final i in items) {
      final d = _day(at(i));
      totals[d] = (totals[d] ?? 0) + amount(i);
    }
    final out = <Widget>[];
    DateTime? current;
    for (final i in items) {
      final d = _day(at(i));
      if (multi && d != current) {
        current = d;
        out.add(Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          color: Colors.white10,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(dayFr(d),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(fcfa(totals[d]!),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
        ));
      }
      out.add(tile(i));
    }
    return out;
  }

  Widget _summary(String title, String sub, int total, Color color) {
    return Card(
      margin: const EdgeInsets.all(12),
      child: ListTile(
        title: Text(title),
        subtitle: Text(sub),
        trailing: Text(fcfa(total),
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: color)),
      ),
    );
  }

  Widget _salesTab(HistoryData d, bool multi) {
    if (d.sales.isEmpty) {
      return const Center(child: Text('Aucune vente sur cette période.'));
    }
    final total = d.sales.fold<int>(0, (a, r) => a + r.sale.total);
    final credit = d.sales
        .where((r) => r.sale.paymentMode == 'credit')
        .fold<int>(0, (a, r) => a + r.sale.total);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _summary(
            '${d.sales.length} vente(s)',
            'Espèces ${fcfa(total - credit)} · Crédit ${fcfa(credit)}',
            total,
            Colors.green),
        ..._grouped<SaleRow>(
          d.sales,
          (r) => r.sale.createdAt,
          (r) => r.sale.total,
          (r) {
            final isCredit = r.sale.paymentMode == 'credit';
            final cust = r.sale.customerId == null
                ? null
                : d.customers[r.sale.customerId];
            final mode = isCredit
                ? (cust == null ? 'Crédit' : 'Crédit ($cust)')
                : 'Espèces';
            final server = d.users[r.sale.userId] ?? '?';
            return ListTile(
              leading: Icon(isCredit ? Icons.credit_score : Icons.payments,
                  color: isCredit ? Colors.orange : Colors.green),
              title: Text(fcfa(r.sale.total)),
              subtitle: Text(
                  'N°${r.sale.id} · ${hourFr(r.sale.createdAt)} · $mode · $server\n${r.items}'),
              isThreeLine: true,
              trailing: IconButton(
                tooltip: 'Réimprimer le reçu',
                icon: const Icon(Icons.print),
                onPressed: () => printSaleReceipt(context, ref, r.sale.id),
              ),
            );
          },
          multi,
        ),
      ],
    );
  }

  Widget _expensesTab(HistoryData d, bool multi) {
    if (d.expenses.isEmpty) {
      return const Center(child: Text('Aucune dépense sur cette période.'));
    }
    final total = d.expenses.fold<int>(0, (a, e) => a + e.amount);
    final cash = d.expenses
        .where((e) => e.fromCash)
        .fold<int>(0, (a, e) => a + e.amount);
    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        _summary(
            '${d.expenses.length} dépense(s)',
            'Caisse ${fcfa(cash)} · Hors caisse ${fcfa(total - cash)}',
            total,
            Colors.redAccent),
        ..._grouped<Expense>(
          d.expenses,
          (e) => e.createdAt,
          (e) => e.amount,
          (e) => ListTile(
            leading:
                const Icon(Icons.arrow_circle_down, color: Colors.redAccent),
            title: Text(e.label),
            subtitle: Text(
                '${hourFr(e.createdAt)} · ${e.fromCash ? 'Caisse' : 'Hors caisse'} · ${d.users[e.userId] ?? '?'}'),
            trailing: Text(fcfa(e.amount),
                style: const TextStyle(color: Colors.redAccent)),
          ),
          multi,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(dataTickProvider, (_, __) => _reload());
    final (from, to) = _range();
    final multi =
        _key != 'Journée de travail' && to.difference(from).inDays > 1;
    final d = _data;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Ventes et dépenses'),
          actions: [
            IconButton(
              tooltip: 'Exporter (Excel, PDF)',
              icon: const Icon(Icons.file_download),
              onPressed: d == null
                  ? null
                  : () => showHistoryExport(context, ref, d, _label(),
                      userName: _owner
                          ? (_userSel == 0 ? null : d.users[_userSel])
                          : _me.name),
            ),
          ],
          bottom: const TabBar(
              tabs: [Tab(text: 'Ventes'), Tab(text: 'Dépenses')]),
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
                      avatar: k == 'Une date' ||
                              k == 'Plage de dates' ||
                              k == 'Journée de travail'
                          ? const Icon(Icons.calendar_month, size: 16)
                          : null,
                      label: Text(k),
                      selected: _key == k,
                      onSelected: (_) {
                        if (k == 'Journée de travail') {
                          _pickWorkDay();
                        } else if (k == 'Une date') {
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
              child: Row(children: [
                Expanded(
                  child: Text(_label(),
                      style: const TextStyle(color: Colors.white70)),
                ),
                if (_owner && d != null)
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<int>(
                      value: _userSel,
                      isExpanded: true,
                      decoration: const InputDecoration(
                          isDense: true, labelText: 'Utilisateur'),
                      items: [
                        const DropdownMenuItem(value: 0, child: Text('Tous')),
                        for (final u in d.userList)
                          DropdownMenuItem(value: u.id, child: Text(u.name)),
                      ],
                      onChanged: (v) {
                        setState(() => _userSel = v ?? 0);
                        _reload();
                      },
                    ),
                  ),
              ]),
            ),
            Expanded(
              child: d == null
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(children: [
                      _salesTab(d, multi),
                      _expensesTab(d, multi),
                    ]),
            ),
          ],
        ),
      ),
    );
  }
}
