import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../format.dart';
import '../providers.dart';
import '../services/export_service.dart';
import '../services/export_writer.dart' show shareBytes;
import '../services/history_service.dart';
import '../services/multi_export.dart';
import '../services/report_service.dart';

/// Ouvre la fenêtre d'export des listes ventes / dépenses affichées
Future<void> showHistoryExport(
  BuildContext context,
  WidgetRef ref,
  HistoryData data,
  String label, {
  String? userName,
}) {
  return showDialog<void>(
    context: context,
    builder: (_) =>
        _HistoryExportDialog(data: data, label: label, userName: userName),
  );
}

List<ExportTable> _tables(HistoryData d, String label) {
  final sales = [...d.sales]
    ..sort((a, b) => a.sale.createdAt.compareTo(b.sale.createdAt));
  final exps = [...d.expenses]..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  var salesTotal = 0;
  final salesRows = <List<Object>>[];
  for (final r in sales) {
    salesTotal += r.sale.total;
    final credit = r.sale.paymentMode == 'credit';
    salesRows.add([
      dayFr(r.sale.createdAt),
      hourFr(r.sale.createdAt),
      r.sale.id,
      d.users[r.sale.userId] ?? '',
      credit ? 'Crédit' : 'Espèces',
      d.customers[r.sale.customerId] ?? '',
      r.items,
      r.sale.total,
    ]);
  }

  var expTotal = 0;
  final expRows = <List<Object>>[];
  for (final e in exps) {
    expTotal += e.amount;
    expRows.add([
      dayFr(e.createdAt),
      hourFr(e.createdAt),
      e.label,
      e.fromCash ? 'Caisse' : 'Hors caisse',
      d.users[e.userId] ?? '',
      e.amount,
    ]);
  }

  return [
    ExportTable(
      title: 'Ventes $label',
      slug: 'ventes',
      headers: [
        'Date', 'Heure', 'N°', 'Serveur', 'Paiement', 'Client', 'Articles',
        'Total (FCFA)'
      ],
      rows: salesRows,
      moneyCols: {7},
      totalRow: ['TOTAL', '', '', '', '', '', '', salesTotal],
    ),
    ExportTable(
      title: 'Dépenses $label',
      slug: 'depenses',
      headers: [
        'Date', 'Heure', 'Libellé', 'Type', 'Saisi par', 'Montant (FCFA)'
      ],
      rows: expRows,
      moneyCols: {5},
      totalRow: ['TOTAL', '', '', '', '', expTotal],
    ),
  ];
}

class _HistoryExportDialog extends ConsumerStatefulWidget {
  const _HistoryExportDialog(
      {required this.data, required this.label, this.userName});
  final HistoryData data;
  final String label;
  final String? userName;

  @override
  ConsumerState<_HistoryExportDialog> createState() =>
      _HistoryExportDialogState();
}

class _HistoryExportDialogState extends ConsumerState<_HistoryExportDialog> {
  String _what = 'both'; // both, sales, expenses
  String _fmt = 'xlsx'; // xlsx, pdf
  bool _busy = false;
  String? _msg;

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
      final est = await ReportService(db).establishmentName(eid);
      final suffix = widget.userName == null ? '' : ' · ${widget.userName}';
      final subtitle = '${widget.label}$suffix';
      final all = _tables(widget.data, subtitle);
      final pick = <ExportTable>[];
      final names = <String>[];
      if (_what != 'expenses') {
        pick.add(all[0]);
        names.add('Ventes');
      }
      if (_what != 'sales') {
        pick.add(all[1]);
        names.add('Dépenses');
      }
      if (pick.every((t) => t.rows.isEmpty)) {
        setState(() {
          _busy = false;
          _msg = 'Aucune donnée à exporter sur cette période.';
        });
        return;
      }
      final part = _what == 'both'
          ? 'ventes_depenses'
          : (_what == 'sales' ? 'ventes' : 'depenses');
      final base = 'maquis_${part}_${_stamp()}';
      if (_fmt == 'pdf') {
        await shareBytes(await pdfMulti(pick, est, subtitle), '$base.pdf',
            'application/pdf', 'Maquis Manager');
      } else {
        await shareBytes(
            xlsxMulti(pick, names),
            '$base.xlsx',
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            'Maquis Manager');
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
    final d = widget.data;
    return AlertDialog(
      title: const Text('Exporter'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.label, style: const TextStyle(color: Colors.white70)),
            Text('${d.sales.length} vente(s) · ${d.expenses.length} dépense(s)',
                style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 16),
            const Text('Contenu'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final e in const {
                'both': 'Ventes + Dépenses',
                'sales': 'Ventes',
                'expenses': 'Dépenses',
              }.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: _what == e.key,
                  onSelected: (_) => setState(() => _what = e.key),
                ),
            ]),
            const SizedBox(height: 16),
            const Text('Format'),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'xlsx', label: Text('Excel')),
                ButtonSegment(value: 'pdf', label: Text('PDF')),
              ],
              selected: {_fmt},
              onSelectionChanged: (s) => setState(() => _fmt = s.first),
            ),
            if (_msg != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(_msg!,
                    style: const TextStyle(color: Colors.redAccent)),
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
