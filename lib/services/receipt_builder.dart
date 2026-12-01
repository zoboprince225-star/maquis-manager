import '../format.dart';
import 'receipt_service.dart';
import 'ticket_settings.dart';

const _map = {
  'à': 'a', 'â': 'a', 'ä': 'a', 'á': 'a', 'ã': 'a', 'å': 'a', 'ç': 'c',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'í': 'i', 'ì': 'i', 'î': 'i',
  'ï': 'i', 'ñ': 'n', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y', 'œ': 'oe',
  'À': 'A', 'Â': 'A', 'Ä': 'A', 'Á': 'A', 'Ã': 'A', 'Å': 'A', 'Ç': 'C',
  'É': 'E', 'È': 'E', 'Ê': 'E', 'Ë': 'E', 'Í': 'I', 'Ì': 'I', 'Î': 'I',
  'Ï': 'I', 'Ñ': 'N', 'Ó': 'O', 'Ò': 'O', 'Ô': 'O', 'Ö': 'O', 'Õ': 'O',
  'Ú': 'U', 'Ù': 'U', 'Û': 'U', 'Ü': 'U', 'Ý': 'Y', 'Œ': 'OE',
  '’': "'", '‘': "'", '“': '"', '”': '"', '«': '"', '»': '"',
  '–': '-', '—': '-', '…': '...', '×': 'x', '·': '-',
};

String _ascii(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    if (r >= 32 && r < 127) {
      b.write(c);
    } else {
      b.write(_map[c] ?? '?');
    }
  }
  return b.toString();
}

String _n(int v) => fcfa(v).replaceAll(' FCFA', '');

/// Une ligne du reçu telle qu'elle sera imprimée (sert à l'aperçu)
class PreviewLine {
  PreviewLine(this.text, this.align, this.bold, this.big, {this.isCut = false});
  final String text;
  final int align; // 0 gauche, 1 centre, 2 droite
  final bool bold;
  final bool big;
  final bool isCut;
}

class ReceiptBuilder {
  ReceiptBuilder(this.width);
  final int width; // 32 (58 mm) ou 48 (80 mm)
  final List<int> _b = [];
  final List<PreviewLine> preview = [];
  int _align = 0;
  bool _bold = false;
  bool _big = false;

  List<int> get bytes => _b;

  void init() {
    _align = 0;
    _bold = false;
    _big = false;
    _b.addAll([0x1B, 0x40]);
  }

  void align(int n) {
    _align = n;
    _b.addAll([0x1B, 0x61, n]);
  }

  void bold(bool on) {
    _bold = on;
    _b.addAll([0x1B, 0x45, on ? 1 : 0]);
  }

  void big(bool on) {
    _big = on;
    _b.addAll([0x1D, 0x21, on ? 0x11 : 0x00]);
  }

  void feed(int n) {
    _b.addAll([0x1B, 0x64, n]);
    preview.add(PreviewLine('', 0, false, false));
  }

  void cut() {
    _b.addAll([0x1D, 0x56, 0x42, 0x00]);
    preview.add(PreviewLine('', 0, false, false, isCut: true));
  }

  void line(String s) {
    final a = _ascii(s);
    _b.addAll(a.codeUnits);
    _b.add(0x0A);
    preview.add(PreviewLine(a, _align, _bold, _big));
  }

  /// Écrit un texte long sur plusieurs lignes, sans couper les mots
  void wrapped(String s, {int? max}) {
    final limit = max ?? width;
    final a = _ascii(s).trim();
    if (a.isEmpty) return;
    var cur = '';
    for (final w in a.split(RegExp(r'\s+'))) {
      var word = w;
      while (word.length > limit) {
        if (cur.isNotEmpty) {
          line(cur);
          cur = '';
        }
        line(word.substring(0, limit));
        word = word.substring(limit);
      }
      if (cur.isEmpty) {
        cur = word;
      } else if (cur.length + 1 + word.length <= limit) {
        cur = '$cur $word';
      } else {
        line(cur);
        cur = word;
      }
    }
    if (cur.isNotEmpty) line(cur);
  }

  void sep() => line('-' * width);

  /// Texte à gauche, valeur à droite
  void lr(String l, String r) {
    final rr = _ascii(r);
    var ll = _ascii(l);
    final room = width - rr.length - 1;
    if (ll.length > room) ll = ll.substring(0, room < 0 ? 0 : room);
    line(ll.padRight(width - rr.length) + rr);
  }

  String fit(String s) {
    final a = _ascii(s);
    return a.length > width ? a.substring(0, width) : a;
  }
}

ReceiptBuilder testReceipt(int width) {
  final r = ReceiptBuilder(width)..init();
  r.align(1);
  r.bold(true);
  r.line('TEST IMPRIMANTE');
  r.bold(false);
  r.line('Maquis Manager');
  r.sep();
  r.align(0);
  r.line('Accents : e a u c -> OK');
  r.lr('Total exemple', '1 400 FCFA');
  r.sep();
  r.align(1);
  r.line('Impression reussie !');
  r.feed(4);
  r.cut();
  return r;
}

List<int> buildTestReceipt(int width) => testReceipt(width).bytes;

ReceiptBuilder saleReceipt(ReceiptData d, int width,
    {TicketSettings? settings}) {
  final t = settings ?? TicketSettings();
  final r = ReceiptBuilder(width)..init();
  r.align(1);

  // En-tête personnalisable
  final title = t.name.trim().isEmpty ? d.establishment : t.name;
  r.bold(true);
  if (t.bigName) {
    r.big(true);
    r.wrapped(title, max: width ~/ 2);
    r.big(false);
  } else {
    r.wrapped(title);
  }
  r.bold(false);
  r.wrapped(t.line2);
  r.wrapped(t.address);
  if (t.phone.trim().isNotEmpty) r.wrapped('Tel : ${t.phone.trim()}');
  r.line('RECU DE VENTE');
  r.sep();

  r.align(0);
  r.line('Date : ${dateFr(d.date)}');
  if (t.showNumber) r.line('Recu No : ${d.saleId}');
  if (t.showServer && d.server.isNotEmpty) r.line('Serveur : ${d.server}');
  if (d.credit && d.customer != null) r.line('Client : ${d.customer}');
  r.sep();
  for (final l in d.lines) {
    r.line(r.fit(l.name));
    r.lr('  ${l.qty} x ${_n(l.price)}', _n(l.qty * l.price));
  }
  r.sep();
  r.bold(true);
  r.lr('TOTAL', '${_n(d.total)} FCFA');
  r.bold(false);
  r.line(d.credit ? 'Paiement : CREDIT (a payer)' : 'Paiement : Especes');
  r.sep();

  // Pied de page personnalisable
  r.align(1);
  r.wrapped(t.footer1);
  r.wrapped(t.footer2);
  r.wrapped(t.footer3);
  r.feed(4);
  r.cut();
  return r;
}

List<int> buildSaleReceipt(ReceiptData d, int width) =>
    saleReceipt(d, width).bytes;
