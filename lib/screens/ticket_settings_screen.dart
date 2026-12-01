import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers.dart';
import '../services/printer_service.dart';
import '../services/receipt_builder.dart';
import '../services/receipt_service.dart';
import '../services/report_service.dart';
import '../services/ticket_settings.dart';
import 'receipt_preview.dart';

class TicketSettingsScreen extends ConsumerStatefulWidget {
  const TicketSettingsScreen({super.key});
  @override
  ConsumerState<TicketSettingsScreen> createState() =>
      _TicketSettingsScreenState();
}

class _TicketSettingsScreenState extends ConsumerState<TicketSettingsScreen> {
  final _name = TextEditingController();
  final _line2 = TextEditingController();
  final _address = TextEditingController();
  final _phone = TextEditingController();
  final _f1 = TextEditingController();
  final _f2 = TextEditingController();
  final _f3 = TextEditingController();
  bool _showServer = true;
  bool _showNumber = true;
  bool _bigName = true;
  bool _loaded = false;

  int get _eid => ref.read(sessionProvider)!.establishmentId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final t = await TicketSettings.load(_eid);
    if (!mounted) return;
    setState(() {
      _apply(t);
      _loaded = true;
    });
  }

  void _apply(TicketSettings t) {
    _name.text = t.name;
    _line2.text = t.line2;
    _address.text = t.address;
    _phone.text = t.phone;
    _f1.text = t.footer1;
    _f2.text = t.footer2;
    _f3.text = t.footer3;
    _showServer = t.showServer;
    _showNumber = t.showNumber;
    _bigName = t.bigName;
  }

  TicketSettings _current() => TicketSettings(
        name: _name.text,
        line2: _line2.text,
        address: _address.text,
        phone: _phone.text,
        footer1: _f1.text,
        footer2: _f2.text,
        footer3: _f3.text,
        showServer: _showServer,
        showNumber: _showNumber,
        bigName: _bigName,
      );

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    await _current().save(_eid);
    if (!mounted) return;
    messenger.showSnackBar(
        const SnackBar(content: Text('Réglages du ticket enregistrés')));
    Navigator.pop(context);
  }

  Future<void> _preview() async {
    final est =
        await ReportService(ref.read(dbProvider)).establishmentName(_eid);
    final width = await PrinterService.paperChars();
    if (!mounted) return;
    final sample = ReceiptData(
      establishment: est,
      saleId: 123,
      date: DateTime.now(),
      server: 'Serveur',
      credit: false,
      lines: [ReceiptLine('Biere 65cl', 2, 700), ReceiptLine('Eau minerale', 1, 300)],
      total: 1700,
    );
    await showReceiptPreview(
      context,
      title: 'Aperçu du ticket',
      builder: saleReceipt(sample, width, settings: _current()),
      successMessage: 'Ticket imprimé',
    );
  }

  Widget _field(TextEditingController c, String label,
      {int max = 40, String? help, TextInputType? type}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: TextField(
        controller: c,
        maxLength: max,
        keyboardType: type,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label, helperText: help),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(sessionProvider)?.role != 'owner') {
      return Scaffold(
        appBar: AppBar(title: const Text('Personnaliser les tickets')),
        body: const Center(child: Text('Réservé au propriétaire.')),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Personnaliser les tickets')),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('En-tête', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                _field(_name, 'Nom affiché',
                    max: 32,
                    help: 'Vide = nom de l’établissement'),
                _field(_line2, 'Ligne libre (slogan…)'),
                _field(_address, 'Adresse'),
                _field(_phone, 'Téléphone', max: 24, type: TextInputType.phone),
                const SizedBox(height: 12),
                Text('Pied de page',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                _field(_f1, 'Ligne 1', max: 60),
                _field(_f2, 'Ligne 2', max: 60),
                _field(_f3, 'Ligne 3', max: 60),
                const SizedBox(height: 12),
                Text('Options', style: Theme.of(context).textTheme.titleMedium),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Nom en grand'),
                  value: _bigName,
                  onChanged: (v) => setState(() => _bigName = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Afficher le numéro du reçu'),
                  value: _showNumber,
                  onChanged: (v) => setState(() => _showNumber = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Afficher le nom du serveur'),
                  value: _showServer,
                  onChanged: (v) => setState(() => _showServer = v),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Les accents sont retirés à l’impression. Ces réglages sont propres à cet établissement et ne sont pas inclus dans la sauvegarde.',
                    style: TextStyle(fontSize: 12, color: Colors.white54),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _preview,
                  icon: const Icon(Icons.receipt_long),
                  label: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Aperçu du ticket')),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _save,
                  child: const Padding(
                      padding: EdgeInsets.all(12), child: Text('Enregistrer')),
                ),
                TextButton(
                  onPressed: () => setState(() => _apply(TicketSettings())),
                  child: const Text('Rétablir les valeurs par défaut'),
                ),
              ],
            ),
    );
  }
}
