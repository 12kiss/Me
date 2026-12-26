import 'package:material_ui/material_ui.dart';

import '../config/supabase_config.dart';
import '../services/contact_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';

const _cities = [
  'Bunia',
  'Goma',
  'Bukavu',
  'Beni',
  'Butembo',
  'Kisangani',
  'Kinshasa',
  'Lubumbashi',
];

Future<List<Map<String, dynamic>>> _loadCountries() async =>
    List<Map<String, dynamic>>.from(
      await supabase.from('countries').select('code, name').order('name'),
    );

/// Choisir sa ville et apparaître dans la liste « Personnes ».
/// Renvoie vrai si le choix a changé.
Future<bool> showListingSheet(BuildContext context, Listing current) async =>
    await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ListingSheet(current: current),
    ) ??
    false;

class ListingSheet extends StatefulWidget {
  const ListingSheet({
    super.key,
    required this.current,
    this.save = ContactService.setListing,
    this.countries = _loadCountries,
    this.saveName = ContactService.setFindable,
  });
  final Future<void> Function({required bool adult}) saveName;
  final Listing current;
  final Future<void> Function({
    required bool visible,
    String city,
    String country,
    bool adult,
  })
  save;
  final Future<List<Map<String, dynamic>>> Function() countries;

  @override
  State<ListingSheet> createState() => _ListingSheetState();
}

class _ListingSheetState extends State<ListingSheet> {
  late final _city = TextEditingController(text: widget.current.city);
  late String _country = widget.current.country ?? 'CD';
  late bool _adult = widget.current.visible || widget.current.byName;
  List<Map<String, dynamic>> _countries = const [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _city.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final found = await widget.countries();
      if (mounted) setState(() => _countries = found);
    } catch (_) {
      // Le pays reste celui de départ.
    }
  }

  Future<void> _nameOnly() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.saveName(adult: _adult);
      if (!mounted) return;
      showMsg(context, 'On peut vous trouver par votre nom.');
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = ContactService.friendlyError(error);
        });
      }
    }
  }

  Future<void> _save(bool visible) async {
    if (visible && _city.text.trim().length < 2) {
      setState(() => _error = 'Écrivez votre ville.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.save(
        visible: visible,
        city: _city.text,
        country: _country,
        adult: _adult,
      );
      if (!mounted) return;
      showMsg(
        context,
        visible
            ? 'Vous êtes dans la liste Personnes.'
            : 'Vous n’apparaissez pas dans la liste.',
      );
      Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = ContactService.friendlyError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Trouver et être trouvé',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Les autres inscrits pourront vous chercher par votre nom et voir votre photo. Avec votre ville, vous apparaissez aussi dans la liste des gens près de vous. Votre e-mail et votre numéro restent cachés.',
            style: TextStyle(color: Nuit.soft),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _city,
            textCapitalization: TextCapitalization.words,
            maxLength: 60,
            decoration: const InputDecoration(
              labelText: 'Votre ville',
              prefixIcon: Icon(Icons.location_city_rounded),
              counterText: '',
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final city in _cities)
                ActionChip(
                  label: Text(city),
                  onPressed: () => setState(() {
                    _city.text = city;
                    _country = 'CD';
                  }),
                ),
            ],
          ),
          if (_countries.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButton<String>(
              value: _countries.any((c) => c['code'] == _country)
                  ? _country
                  : null,
              isExpanded: true,
              hint: const Text('Votre pays'),
              items: [
                for (final country in _countries)
                  DropdownMenuItem(
                    value: country['code'].toString(),
                    child: Text(country['name'].toString()),
                  ),
              ],
              onChanged: (value) =>
                  setState(() => _country = value ?? _country),
            ),
          ],
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _adult,
            title: const Text('J’ai 18 ans ou plus'),
            subtitle: const Text(
              'Avant 18 ans, seule votre école vous voit.',
              style: TextStyle(color: Nuit.soft),
            ),
            onChanged: (value) => setState(() => _adult = value ?? false),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFFF9B9B)),
              ),
            ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: _busy || !_adult ? null : () => _save(true),
              child: Text(
                widget.current.visible
                    ? 'Enregistrer'
                    : 'Apparaître dans la liste',
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _busy || !_adult ? null : _nameOnly,
              child: const Text('Seulement par mon nom, sans ville'),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: TextButton(
              onPressed: _busy ? null : () => _save(false),
              child: Text(
                widget.current.visible || widget.current.byName
                    ? 'Ne plus être trouvé'
                    : 'Non merci',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
