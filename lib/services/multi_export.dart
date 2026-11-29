import 'package:excel/excel.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../format.dart';
import 'export_service.dart';

String _safe(String s) => s
    .replaceAll('’', "'")
    .replaceAll('‘', "'")
    .replaceAll('“', '"')
    .replaceAll('”', '"')
    .replaceAll('…', '...')
    .replaceAll('×', 'x')
    .replaceAll('·', '-')
    .replaceAll('–', '-')
    .replaceAll('—', '-')
    .replaceAll('→', '->')
    .replaceAll('€', 'EUR');

CellValue _cell(Object v) =>
    v is int ? IntCellValue(v) : TextCellValue(v.toString());

/// Un classeur Excel : une feuille par tableau
List<int> xlsxMulti(List<ExportTable> tables, List<String> names) {
  final ex = Excel.createExcel();
  final first = ex.getDefaultSheet()!;
  for (var i = 0; i < tables.length; i++) {
    final t = tables[i];
    if (i == 0) ex.rename(first, names[i]);
    final sheet = ex[names[i]];
    sheet.appendRow([TextCellValue(t.title)]);
    sheet.appendRow([for (final h in t.headers) TextCellValue(h)]);
    for (final r in t.rows) {
      sheet.appendRow([for (final c in r) _cell(c)]);
    }
    if (t.totalRow != null) {
      sheet.appendRow([for (final c in t.totalRow!) _cell(c)]);
    }
  }
  return ex.save() ?? <int>[];
}

/// Un PDF (paysage) avec tous les tableaux à la suite
Future<List<int>> pdfMulti(
    List<ExportTable> tables, String establishment, String subtitle) async {
  final doc = pw.Document();
  final children = <pw.Widget>[
    pw.Text(_safe(establishment),
        style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
    pw.Text(_safe(subtitle), style: const pw.TextStyle(fontSize: 10)),
    pw.SizedBox(height: 10),
  ];
  for (final t in tables) {
    children.add(pw.Text(_safe(t.title),
        style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)));
    children.add(pw.SizedBox(height: 4));
    if (t.rows.isEmpty) {
      children.add(pw.Text('Aucune donnée sur cette période.',
          style: const pw.TextStyle(fontSize: 9)));
    } else {
      String cell(int col, Object v) =>
          (v is int && t.moneyCols.contains(col)) ? fcfa(v) : _safe(v.toString());
      List<String> line(List<Object> r) =>
          [for (var i = 0; i < r.length; i++) cell(i, r[i])];
      final data = <List<String>>[
        for (final r in t.rows) line(r),
        if (t.totalRow != null) line(t.totalRow!),
      ];
      final Map<int, pw.Alignment> align = {
        for (var i = 0; i < t.headers.length; i++)
          if (t.moneyCols.contains(i) || t.headers[i] == 'N°')
            i: pw.Alignment.centerRight,
      };
      final Map<int, pw.TableColumnWidth> widths = {
        for (var i = 0; i < t.headers.length; i++)
          if (t.headers[i] == 'Articles' ||
              t.headers[i] == 'Libellé' ||
              t.headers[i] == 'Détail')
            i: const pw.FlexColumnWidth(3),
      };
      children.add(pw.TableHelper.fromTextArray(
        headers: [for (final h in t.headers) _safe(h)],
        data: data,
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
        cellStyle: const pw.TextStyle(fontSize: 8),
        headerDecoration: const pw.BoxDecoration(color: PdfColors.grey300),
        cellAlignments: align,
        columnWidths: widths,
      ));
    }
    children.add(pw.SizedBox(height: 16));
  }
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(28),
    build: (ctx) => children,
  ));
  return doc.save();
}
