import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../format.dart';
import '../providers.dart';
import '../services/exchange_service.dart';
import '../services/sales_service.dart';
import '../services/stock_service.dart';
import 'customers_screen.dart';
import 'receipt_actions.dart';

class ExchangeScreen extends ConsumerStatefulWidget {
  const ExchangeScreen({super.key});
  @override
  ConsumerState<ExchangeScreen> createState() => _ExchangeScreenState();
}

class _ExchangeScreenState extends ConsumerState<ExchangeScreen> {
  List<StockRow> _stock = [];
  List<CustomerBalance> _customers = [];
  bool _loaded = false;
  final Map<int, int> _ret = {}; // boisson -> quantité rendue
  final Map<int, bool> _damaged = {}; // boisson rendue abîmée
  final Map<int, TextEditingController> _price = {}; // prix de reprise
  final Map<int, int> _take = {}; // boisson -> quantité prise
  String _mode = 'cash';
  int? _customerId;
  DateTime? _at; // null = date et heure du jour
  String? _error;

  int get _eid => ref.read(sessionProvider)!.establishmentId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final st = await ref.read(stockServiceProvider).rows(_eid);
    final cus = await ref.read(salesServiceProvider).customers(_eid);
    if (!mounted) return;
    setState(() {
      _stock = st;
      _customers = cus;
      for (final r in st) {
        _price.putIfAbsent(r.drink.id,
            () => TextEditingController(text: '${r.drink.salePrice}'));
      }
      _loaded = true;
    });
  }

  int _retPrice(StockRow r) =>
      int.tryParse(_price[r.drink.id]?.text ?? '') ?? r.drink.salePrice;
  int get _retTotal => _stock.fold<int>(
      0, (a, r) => a + (_ret[r.drink.id] ?? 0) * _retPrice(r));
  int get _takeTotal => _stock.fold<int>(
      0, (a, r) => a + (_take[r.drink.id] ?? 0) * r.drink.salePrice);
  int get _diff => _takeTotal - _retTotal;
  int _back(int id) => (_damaged[id] ?? false) ? 0 : (_ret[id] ?? 0);
  bool get _hasRet => _ret.values.any((q) => q > 0);
  bool get _hasTake => _take.values.any((q) => q > 0);

  Future<void> _validate() async {
    final returned = [
      for (final r in _stock)
        if ((_ret[r.drink.id] ?? 0) > 0)
          ExchangeLine(
              drinkId: r.drink.id,
              qty: _ret[r.drink.id]!,
              price: _retPrice(r),
              damaged: _damaged[r.drink.id] ?? false),
    ];
    final taken = [
      for (final r in _stock)
        if ((_take[r.drink.id] ?? 0) > 0)
          ExchangeLine(
              drinkId: r.drink.id,
              qty: _take[r.drink.id]!,
              price: r.drink.salePrice),
    ];
    final user = ref.read(sessionProvider)!;
    final err = await ExchangeService(ref.read(dbProvider)).record(
      eid: _eid,
      userId: user.id,
      returned: returned,
      taken: taken,
      mode: _mode,
      customerId: _mode == 'credit' ? _customerId : null,
      at: _at,
    );
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    ref.read(dataTickProvider.notifier).state++;
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Échange enregistré')));
    await offerReceipt(context, ref);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _askQty(
      String name, int current, int? max, ValueChanged<int> onSet) async {
    final c = TextEditingController(text: current > 0 ? '$current' : '');
    c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    final v = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(name),
        content: TextField(
          controller: c,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: InputDecoration(
            labelText: 'Quantité',
            helperText: max == null ? null : 'Maximum : $max',
          ),
          onSubmitted: (t) => Navigator.pop(ctx, int.tryParse(t) ?? 0),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(c.text) ?? 0),
              child: const Text('OK')),
        ],
      ),
    );
    if (v == null) return;
    var q = v;
    if (max != null && q > max) {
      q = max;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Stock insuffisant : maximum $max')));
      }
    }
    setState(() => onSet(q));
  }

  Widget _stepper({
    required int qty,
    required VoidCallback minus,
    required VoidCallback? plus,
    required VoidCallback onTap,
  }) {
    const compact = BoxConstraints(minWidth: 36, minHeight: 36);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      IconButton(
          padding: EdgeInsets.zero,
          constraints: compact,
          icon: const Icon(Icons.remove_circle_outline),
          onPressed: qty > 0 ? minus : null),
      InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          width: 46,
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white24),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text('$qty',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: qty > 0 ? null : Colors.white54)),
        ),
      ),
      IconButton(
          padding: EdgeInsets.zero,
          constraints: compact,
          icon: const Icon(Icons.add_circle_outline),
          onPressed: plus),
    ]);
  }

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
        child: Text(t,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
      );

  Widget _retTile(StockRow r) {
    final id = r.drink.id;
    final q = _ret[id] ?? 0;
    return Column(children: [
      ListTile(
        title: Text(r.drink.name),
        subtitle: Text('${fcfa(r.drink.salePrice)} · stock ${r.stock}'),
        trailing: _stepper(
          qty: q,
          minus: () => setState(() => _ret[id] = q - 1),
          plus: () => setState(() => _ret[id] = q + 1),
          onTap: () => _askQty(r.drink.name, q, null, (v) => _ret[id] = v),
        ),
      ),
      if (q > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(children: [
            SizedBox(
              width: 140,
              child: TextField(
                controller: _price[id],
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(
                    labelText: 'Prix de reprise', isDense: true),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Abîmée'),
                subtitle: const Text('non revendable'),
                value: _damaged[id] ?? false,
                onChanged: (v) => setState(() => _damaged[id] = v ?? false),
              ),
            ),
          ]),
        ),
    ]);
  }

  Widget _takeTile(StockRow r) {
    final id = r.drink.id;
    final q = _take[id] ?? 0;
    final avail = r.stock + _back(id);
    return ListTile(
      title: Text(r.drink.name),
      subtitle: Text('${fcfa(r.drink.salePrice)} · stock $avail',
          style: TextStyle(color: avail <= 0 ? Colors.redAccent : null)),
      trailing: _stepper(
        qty: q,
        minus: () => setState(() => _take[id] = q - 1),
        plus: q < avail ? () => setState(() => _take[id] = q + 1) : null,
        onTap: () => _askQty(r.drink.name, q, avail, (v) => _take[id] = v),
      ),
    );
  }

  Widget _summary() {
    final d = _diff;
    final text = d > 0
        ? 'Le client paie ${fcfa(d)}'
        : (d < 0
            ? 'Tu rends ${fcfa(-d)} au client (espèces)'
            : 'Aucun écart d’argent');
    final color =
        d > 0 ? Colors.green : (d < 0 ? Colors.orange : Colors.white70);
    Widget row(String l, int v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [Text(l), Text(fcfa(v))],
          ),
        );
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 16, 12, 8),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          row('Boissons rendues', _retTotal),
          row('Boissons prises', _takeTotal),
          const Divider(),
          Text(text,
              style: TextStyle(
                  fontSize: 17, fontWeight: FontWeight.bold, color: color)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showPay = _hasRet && _hasTake && _diff > 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Échange')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _stock.isEmpty
              ? const Center(
                  child: Text('Crée d’abord des boissons dans le catalogue.'))
              : ListView(
                  padding: const EdgeInsets.only(bottom: 16),
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                      child: Text(
                          'Le client rend une ou plusieurs boissons et en prend d’autres. L’écart d’argent est calculé automatiquement.',
                          style: TextStyle(color: Colors.white70)),
                    ),
                    _section('1. Le client rend'),
                    for (final r in _stock) _retTile(r),
                    _section('2. Le client prend'),
                    for (final r in _stock) _takeTile(r),
                    _summary(),
                    if (showPay)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Column(children: [
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(
                                  value: 'cash',
                                  label: Text('Espèces'),
                                  icon: Icon(Icons.payments)),
                              ButtonSegment(
                                  value: 'credit',
                                  label: Text('Crédit'),
                                  icon: Icon(Icons.credit_score)),
                            ],
                            selected: {_mode},
                            onSelectionChanged: (s) =>
                                setState(() => _mode = s.first),
                          ),
                          if (_mode == 'credit')
                            Row(children: [
                              Expanded(
                                child: DropdownButtonFormField<int>(
                                  value: _customerId,
                                  isExpanded: true,
                                  hint: const Text('Choisir le client'),
                                  items: [
                                    for (final c in _customers)
                                      DropdownMenuItem(
                                          value: c.customer.id,
                                          child: Text(c.customer.name)),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _customerId = v),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.person_add),
                                onPressed: () async {
                                  final id = await showCustomerForm(context, ref);
                                  if (id != null) {
                                    await _load();
                                    setState(() => _customerId = id);
                                  }
                                },
                              ),
                            ]),
                        ]),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                      child: _WhenField(
                          value: _at,
                          onChanged: (v) => setState(() => _at = v)),
                    ),
                  ],
                ),
      bottomNavigationBar: !_loaded
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(_error!,
                            style: const TextStyle(color: Colors.redAccent)),
                      ),
                    FilledButton(
                      onPressed: (_hasRet && _hasTake) ? _validate : null,
                      child: const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('Valider l’échange')),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Champ « Date et heure » : null = maintenant (automatique)
class _WhenField extends StatelessWidget {
  const _WhenField({required this.value, required this.onChanged});
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;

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
          labelText: 'Date et heure de l’échange',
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