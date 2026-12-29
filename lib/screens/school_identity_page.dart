import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

import '../services/campus.dart';
import '../services/registry.dart';
import '../ui.dart';
import '../widgets/nuit.dart';
import '../widgets/school_form.dart';
import '../widgets/school_reads.dart';
import '../widgets/school_spaces.dart';

String _t(Object? value) => value?.toString() ?? '';

/// Ce qui s'écrit en haut des bulletins : nom, adresse, logo et cachet.
class SchoolIdentityPage extends StatefulWidget {
  const SchoolIdentityPage({super.key, required this.registry});
  final Registry registry;

  @override
  State<SchoolIdentityPage> createState() => _SchoolIdentityPageState();
}

class _SchoolIdentityPageState extends State<SchoolIdentityPage>
    with SchoolReads {
  Line _school = {};
  Uint8List? _logo, _stamp;

  @override
  Future<void> read() async {
    _school = await widget.registry.identity();
    _logo = await Registry.image(_school['logo_path']);
    _stamp = await Registry.image(_school['stamp_path']);
  }

  void _say(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _edit() async {
    final data = await schoolForm(context, 'Identité de l’école', [
      SchoolField('name', 'Nom de l’école', initial: _t(_school['name'])),
      SchoolField(
        'address',
        'Adresse et ville',
        initial: _t(_school['address']),
        optional: true,
        lines: 2,
      ),
      SchoolField(
        'phone',
        'Téléphone',
        initial: _t(_school['phone']),
        optional: true,
      ),
      SchoolField(
        'email',
        'E-mail de l’école',
        initial: _t(_school['email']),
        optional: true,
      ),
      SchoolField(
        'motto',
        'Devise',
        initial: _t(_school['motto']),
        optional: true,
      ),
      SchoolField(
        'approval',
        'Numéro d’agrément',
        initial: _t(_school['approval']),
        optional: true,
      ),
    ]);
    if (data == null) return;
    try {
      await widget.registry.saveIdentity(data);
      await load();
      if (mounted) _say('Identité enregistrée.');
    } catch (error) {
      if (mounted) _say(registryError(error));
    }
  }

  Future<void> _image(String kind) async {
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 900,
        maxHeight: 900,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.lengthInBytes > 1048576) {
        if (mounted) _say('Image trop lourde : 1 Mo au plus.');
        return;
      }
      await widget.registry.setImage(kind, bytes);
      await load();
      if (mounted) _say('Image enregistrée.');
    } catch (error) {
      if (mounted) _say(registryError(error));
    }
  }

  Widget _picture(String title, String why, Uint8List? bytes, String kind) =>
      GlowCard(
        onTap: () => _image(kind),
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Container(
              width: 84,
              height: 84,
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: bytes == null
                  ? const Icon(
                      Icons.add_photo_alternate_rounded,
                      size: 34,
                      color: Color(0xFF6B7694),
                    )
                  : Image.memory(bytes, fit: BoxFit.contain),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(why, style: const TextStyle(color: Nuit.soft)),
                ],
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => SpacePage(
    title: 'Identité de l’école',
    child: state(
      () => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SpacePanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.user(
                  _t(_school['name']),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                for (final key in [
                  'motto',
                  'address',
                  'phone',
                  'email',
                  'approval',
                ])
                  if (_t(_school[key]).isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text.user(_t(_school[key])),
                    ),
              ],
            ),
          ),
          EnvolButton(label: 'Modifier', onPressed: _edit),
          const SizedBox(height: 12),
          _picture(
            'Logo',
            'Visible par tous, en haut des bulletins.',
            _logo,
            'logo',
          ),
          _picture(
            'Cachet et signature',
            'Gardé par la direction. Il s’imprime seulement sur les PDF qu’elle fait elle-même.',
            _stamp,
            'cachet',
          ),
        ],
      ),
    ),
  );
}
