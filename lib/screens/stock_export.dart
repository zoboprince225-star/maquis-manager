import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../format.dart';
import '../providers.dart';
import '../services/export_service.dart';
import '../services/export_writer.dart';
import '../services/report_service.dart';
import '../services/stock_service.dart';

/// Export de l'état des stocks. `filter` = filtre actuellement affiché
/// ('Tous', 'Épuisé', 'Presque épuisé' ou 'Normal').
Future<void> showStockExport(
    BuildContext context, WidgetRef ref, String filter) {
  return showDialog<void>(
    context: context,
    builder: (_) => _StockExportDialog(filter: filter),
  );
}

class _StockExportDialog extends ConsumerStatefulWidget {
  const _StockExportDialog({required this.filter});
  final String filter;
  @override
  ConsumerState<_StockExportDialog> createState() => _StockExportDialogState();
}

class _StockExportDialogState extends ConsumerState<_StockExportDialog> {
  bool _all = false; // false = liste affichée
  String _fmt = 'xlsx';
  bool _busy = false;
  String? _msg;

  bool get _filtered => widget.filter != 'Tous';

  String _stamp() {
    final n = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${n.year}${two(n.month)}${two(n.day)}';
  }

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _msg = null;
    });
    try {
      final db = ref.read(dbProvider);
      final eid = ref.read(sessionProvider)!.establishmentId;
      final all = await StockService(db).rows(eid);
      final onlyShown = _filtered && !_all;
      final rows =
          onlyShown ? all.where((r) => r.label == widget.filter).toList() : all;
      if (rows.isEmpty) {
        setState(() {
          _busy = false;
          _msg = 'Aucune boisson à exporter.';
        });
        return;
      }
      var stock = 0;
      var buy = 0;
      var sell = 0;
      final data = <List<Object>>[];
      for (final r in rows) {
        final vb = r.stock * r.drink.purchasePrice;
        final vs = r.stock * r.drink.salePrice;
        stock += r.stock;
        buy += vb;
        sell += vs;
        data.add([
          r.drink.name,
          r.drink.category ?? '',
          r.stock,
          r.drink.alertThreshold,
          r.label,
          r.drink.purchasePrice,
          vb,
          r.drink.salePrice,
          vs,
        ]);
      }
      final table = ExportTable(
        title:
            'État du stock au ${dayFr(DateTime.now())}${onlyShown ? ' — ${widget.filter}' : ''}',
        slug: 'stock',
        headers: [
          'Boisson', 'Catégorie', 'Stock', 'Seuil d’alerte', 'État',
          'Prix d’achat (FCFA)', 'Valeur à l’achat (FCFA)',
          'Prix de vente (FCFA)', 'Valeur à la vente (FCFA)'
        ],
        rows: data,
        moneyCols: {5, 6, 7, 8},
        totalRow: ['TOTAL', '', stock, '', '', '', buy, '', sell],
      );
      final base = 'maquis_stock_${_stamp()}';
      switch (_fmt) {
        case 'csv':
          await shareBytes(toCsv(table), '$base.csv', 'text/csv', table.title);
        case 'pdf':
          final est = await ReportService(db).establishmentName(eid);
          await shareBytes(await toPdf(table, est), '$base.pdf',
              'application/pdf', table.title);
        default:
          await shareBytes(
              toXlsx(table),
              '$base.xlsx',
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
              table.title);
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _msg = 'Erreur d’export : $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Exporter l’état des stocks'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_filtered) ...[
              const Text('Contenu'),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                ChoiceChip(
                  label: Text('Liste affichée (${widget.filter})'),
                  selected: !_all,
                  onSelected: (_) => setState(() => _all = false),
                ),
                ChoiceChip(
                  label: const Text('Tout le stock'),
                  selected: _all,
                  onSelected: (_) => setState(() => _all = true),
                ),
              ]),
              const SizedBox(height: 16),
            ],
            const Text('Format'),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'xlsx', label: Text('Excel')),
                ButtonSegment(value: 'pdf', label: Text('PDF')),
                ButtonSegment(value: 'csv', label: Text('CSV')),
              ],
              selected: {_fmt},
              onSelectionChanged: (s) => setState(() => _fmt = s.first),
            ),
            if (_msg != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child:
                    Text(_msg!, style: const TextStyle(color: Colors.redAccent)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Annuler')),
        FilledButton.icon(
          onPressed: _busy ? null : _export,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.share),
          label: const Text('Exporter'),
        ),
      ],
    );
  }
}
