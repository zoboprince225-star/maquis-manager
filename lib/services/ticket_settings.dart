import 'package:shared_preferences/shared_preferences.dart';

/// Réglages de l'en-tête et du pied de page des tickets (par établissement)
class TicketSettings {
  TicketSettings({
    this.name = '',
    this.line2 = '',
    this.address = '',
    this.phone = '',
    this.footer1 = 'Merci de votre visite !',
    this.footer2 = '',
    this.footer3 = '',
    this.showServer = true,
    this.showNumber = true,
    this.bigName = true,
  });

  final String name;
  final String line2;
  final String address;
  final String phone;
  final String footer1;
  final String footer2;
  final String footer3;
  final bool showServer;
  final bool showNumber;
  final bool bigName;

  static String _k(int eid, String f) => 'ticket_${eid}_$f';

  static Future<TicketSettings> load(int eid) async {
    final p = await SharedPreferences.getInstance();
    String s(String f, String def) => p.getString(_k(eid, f)) ?? def;
    bool b(String f, bool def) => p.getBool(_k(eid, f)) ?? def;
    return TicketSettings(
      name: s('name', ''),
      line2: s('line2', ''),
      address: s('address', ''),
      phone: s('phone', ''),
      footer1: s('footer1', 'Merci de votre visite !'),
      footer2: s('footer2', ''),
      footer3: s('footer3', ''),
      showServer: b('showServer', true),
      showNumber: b('showNumber', true),
      bigName: b('bigName', true),
    );
  }

  Future<void> save(int eid) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_k(eid, 'name'), name.trim());
    await p.setString(_k(eid, 'line2'), line2.trim());
    await p.setString(_k(eid, 'address'), address.trim());
    await p.setString(_k(eid, 'phone'), phone.trim());
    await p.setString(_k(eid, 'footer1'), footer1.trim());
    await p.setString(_k(eid, 'footer2'), footer2.trim());
    await p.setString(_k(eid, 'footer3'), footer3.trim());
    await p.setBool(_k(eid, 'showServer'), showServer);
    await p.setBool(_k(eid, 'showNumber'), showNumber);
    await p.setBool(_k(eid, 'bigName'), bigName);
  }
}
