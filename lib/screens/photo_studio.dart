import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image_picker/image_picker.dart';

import '../services/device_files.dart';
import '../services/photo_edit.dart';
import '../ui.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';

/// La photo retouchée et sa légende.
typedef StudioResult = ({Uint8List bytes, String caption});

/// L'atelier photo : filtres, réglages, cadrage, puis envoyer ou enregistrer.
class PhotoStudio extends StatefulWidget {
  const PhotoStudio({
    super.key,
    required this.bytes,
    this.title = 'Envoyer cette photo ?',
    this.action = 'Envoyer la photo',
    this.caption = true,
    this.ratio,
    this.saveOnly = false,
    this.hint,
  });
  final Uint8List bytes;
  final String title, action;
  final bool caption, saveOnly;

  /// Une forme imposée : la photo d'école est toujours en 3 sur 4.
  final double? ratio;
  final String? hint;

  static Future<StudioResult?> open(
    BuildContext context,
    Uint8List bytes, {
    String title = 'Envoyer cette photo ?',
    String action = 'Envoyer la photo',
    bool caption = true,
    double? ratio,
    String? hint,
  }) => Navigator.push<StudioResult>(
    context,
    MaterialPageRoute(
      builder: (_) => PhotoStudio(
        bytes: bytes,
        title: title,
        action: action,
        caption: caption,
        ratio: ratio,
        hint: hint,
      ),
    ),
  );

  /// Depuis les outils : choisir une photo, la retoucher, l'enregistrer.
  static Future<void> retouch(BuildContext context) async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!context.mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => PhotoStudio(
            bytes: bytes,
            title: 'Atelier photo',
            caption: false,
            saveOnly: true,
          ),
        ),
      );
    } catch (_) {
      if (context.mounted) {
        showMsg(context, 'Photo illisible.', isError: true);
      }
    }
  }

  @override
  State<PhotoStudio> createState() => _PhotoStudioState();
}

enum _Tab {
  filters('Filtres', Icons.auto_awesome_rounded),
  tune('Réglages', Icons.tune_rounded),
  crop('Cadrer', Icons.crop_rounded);

  const _Tab(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _PhotoStudioState extends State<PhotoStudio> {
  final _caption = TextEditingController();
  late PhotoEdit _edit = PhotoEdit(ratio: widget.ratio);
  ui.Image? _photo, _small;
  Tones? _improved;
  _Tab _tab = _Tab.filters;
  bool _busy = false, _compare = false, _broken = false;
  double _zoomStart = 1;

  static const _shapes = <(String, double?)>[
    ('Entière', null),
    ('Carré', 1),
    ('4:5', 4 / 5),
    ('9:16', 9 / 16),
    ('16:9', 16 / 9),
  ];

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void dispose() {
    _caption.dispose();
    _photo?.dispose();
    _small?.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    try {
      final photo = await openPhoto(widget.bytes);
      final small = await openPhoto(widget.bytes, side: 200);
      final improved = await improvePhoto(photo);
      if (!mounted) {
        photo.dispose();
        small.dispose();
        return;
      }
      setState(() {
        _photo = photo;
        _small = small;
        _improved = improved;
      });
    } catch (_) {
      if (mounted) setState(() => _broken = true);
    }
  }

  Future<void> _done() async {
    final photo = _photo;
    if (photo == null || _busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await renderPhoto(photo, _edit);
      if (!mounted) return;
      Navigator.pop<StudioResult>(context, (
        bytes: bytes,
        caption: _caption.text.trim(),
      ));
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMsg(context, 'Photo impossible à préparer.', isError: true);
    }
  }

  Future<void> _save() async {
    final photo = _photo;
    if (photo == null || _busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await renderPhoto(photo, _edit);
      final where = await DeviceFiles.save(
        'COLOMBE-photo-${DateTime.now().millisecondsSinceEpoch}.jpg',
        bytes,
      );
      if (mounted && where != null) {
        showMsg(context, 'Photo enregistrée : $where');
      }
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Enregistrement impossible.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _zoom(ScaleUpdateDetails touch, Size box, Size photo) {
    final whole = _edit.turned(photo), part = _edit.frame(photo);
    setState(() {
      _edit = _edit.copy(
        zoom: (_zoomStart * touch.scale).clamp(1.0, 5.0),
        center: Offset(
          (part.center.dx - touch.focalPointDelta.dx * part.width / box.width) /
              whole.width,
          (part.center.dy -
                  touch.focalPointDelta.dy * part.height / box.height) /
              whole.height,
        ),
      );
    });
  }

  Widget _preview(ui.Image photo) {
    final size = Size(photo.width.toDouble(), photo.height.toDouble());
    final part = _edit.frame(size);
    return Center(
      child: AspectRatio(
        aspectRatio: part.width / part.height,
        child: LayoutBuilder(
          builder: (context, box) => GestureDetector(
            onLongPressStart: (_) => setState(() => _compare = true),
            onLongPressEnd: (_) => setState(() => _compare = false),
            onScaleStart: (_) => _zoomStart = _edit.zoom,
            onScaleUpdate: (touch) => _zoom(touch, box.biggest, size),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: CustomPaint(
                size: Size.infinite,
                painter: _PhotoPainter(
                  photo,
                  _compare
                      ? PhotoEdit(
                          turns: _edit.turns,
                          mirror: _edit.mirror,
                          ratio: _edit.ratio,
                          zoom: _edit.zoom,
                          center: _edit.center,
                        )
                      : _edit,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _slider(
    String label,
    double value,
    ValueChanged<double> change, {
    double min = -1,
  }) => Row(
    children: [
      SizedBox(
        width: 88,
        child: Text(label, style: const TextStyle(fontSize: 13)),
      ),
      Expanded(
        child: Slider(
          value: value,
          min: min,
          // Le milieu se retrouve facilement.
          onChanged: (v) => change(min < 0 && v.abs() < .04 ? 0 : v),
          semanticFormatterCallback: (v) => '${(v * 100).round()}',
        ),
      ),
      SizedBox(
        width: 34,
        child: Text.user(
          '${(value * 100).round()}',
          textAlign: TextAlign.end,
          style: const TextStyle(fontSize: 13, color: Nuit.soft),
        ),
      ),
    ],
  );

  Widget _filters(ui.Image small) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      SizedBox(
        height: 100,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          children: [
            for (final (i, filter) in PhotoFilter.all.indexed)
              Semantics(
                button: true,
                selected: i == _edit.filter,
                label: tr(filter.name),
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => setState(
                    () => _edit = _edit.copy(filter: i, strength: 1),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: SizedBox(
                      width: 72,
                      child: Column(
                        children: [
                          Container(
                            width: 72,
                            height: 72,
                            clipBehavior: Clip.antiAlias,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            foregroundDecoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: i == _edit.filter
                                    ? Nuit.aqua
                                    : Nuit.trait,
                                width: i == _edit.filter ? 3 : 1,
                              ),
                            ),
                            child: CustomPaint(
                              painter: _PhotoPainter(
                                small,
                                PhotoEdit(
                                  filter: i,
                                  ratio: 1,
                                  turns: _edit.turns,
                                  mirror: _edit.mirror,
                                  auto: _edit.auto,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            filter.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: i == _edit.filter
                                  ? FontWeight.w800
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      if (_edit.filter > 0)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: _slider(
            'Force',
            _edit.strength,
            (v) => setState(() => _edit = _edit.copy(strength: v)),
            min: 0,
          ),
        ),
    ],
  );

  Widget _tune() => ListView(
    padding: const EdgeInsets.symmetric(horizontal: 14),
    children: [
      Align(
        alignment: Alignment.centerLeft,
        child: FilterChip(
          avatar: const Icon(Icons.auto_fix_high_rounded, size: 18),
          label: const Text('Améliorer'),
          selected: _edit.auto != null,
          showCheckmark: false,
          onSelected: (on) => setState(
            () => _edit = _edit.copy(auto: () => on ? _improved : null),
          ),
        ),
      ),
      _slider(
        'Lumière',
        _edit.light,
        (v) => setState(() => _edit = _edit.copy(light: v)),
      ),
      _slider(
        'Contraste',
        _edit.contrast,
        (v) => setState(() => _edit = _edit.copy(contrast: v)),
      ),
      _slider(
        'Couleurs',
        _edit.color,
        (v) => setState(() => _edit = _edit.copy(color: v)),
      ),
      _slider(
        'Chaleur',
        _edit.warmth,
        (v) => setState(() => _edit = _edit.copy(warmth: v)),
      ),
      _slider(
        'Bords sombres',
        _edit.vignette,
        (v) => setState(() => _edit = _edit.copy(vignette: v)),
        min: 0,
      ),
    ],
  );

  Widget _crop() => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        children: [
          if (widget.ratio == null)
            Wrap(
              spacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final (name, shape) in _shapes)
                  ChoiceChip(
                    label: Text(name),
                    selected: _edit.ratio == shape,
                    showCheckmark: false,
                    onSelected: (_) => setState(
                      () => _edit = _edit.copy(
                        ratio: () => shape,
                        zoom: 1,
                        center: const Offset(.5, .5),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.center,
            children: [
              TextButton.icon(
                onPressed: () => setState(
                  () => _edit = _edit.copy(
                    turns: (_edit.turns + 1) % 4,
                    zoom: 1,
                    center: const Offset(.5, .5),
                  ),
                ),
                icon: const Icon(Icons.rotate_right_rounded),
                label: const Text('Tourner'),
              ),
              TextButton.icon(
                onPressed: () =>
                    setState(() => _edit = _edit.copy(mirror: !_edit.mirror)),
                icon: const Icon(Icons.flip_rounded),
                label: const Text('Miroir'),
              ),
            ],
          ),
          _slider(
            'Zoom',
            (_edit.zoom - 1) / 4,
            (v) => setState(() => _edit = _edit.copy(zoom: 1 + v * 4)),
            min: 0,
          ),
          const Text(
            'Glisse la photo pour la placer.',
            style: TextStyle(color: Nuit.soft, fontSize: 13),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final photo = _photo, small = _small;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          IconButton(
            tooltip: tr('Tout remettre comme avant'),
            onPressed: photo == null
                ? null
                : () => setState(() => _edit = PhotoEdit(ratio: widget.ratio)),
            icon: const Icon(Icons.restart_alt_rounded),
          ),
          IconButton(
            tooltip: tr('Enregistrer dans la galerie'),
            onPressed: photo == null || _busy ? null : _save,
            icon: const Icon(Icons.save_alt_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: _broken
            ? const Center(child: Text('Photo illisible.'))
            : photo == null || small == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  if (widget.hint case final hint?)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                      child: Text(
                        hint,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Nuit.soft),
                      ),
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                      child: _preview(photo),
                    ),
                  ),
                  SizedBox(
                    height: 158,
                    child: switch (_tab) {
                      _Tab.filters => _filters(small),
                      _Tab.tune => _tune(),
                      _Tab.crop => _crop(),
                    },
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final tab in _Tab.values)
                        Expanded(
                          child: TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: tab == _tab
                                  ? Nuit.aqua
                                  : Nuit.soft,
                            ),
                            onPressed: () => setState(() => _tab = tab),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(tab.icon, size: 20),
                                  const SizedBox(width: 7),
                                  Text(tab.label),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
                    child: widget.saveOnly
                        ? SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _busy ? null : _save,
                              icon: const Icon(Icons.save_alt_rounded),
                              label: const Text('Enregistrer dans la galerie'),
                            ),
                          )
                        : !widget.caption
                        ? SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed: _busy ? null : _done,
                              icon: const Icon(Icons.check_rounded),
                              label: Text(widget.action),
                            ),
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _caption,
                                  maxLength: 1000,
                                  minLines: 1,
                                  maxLines: 3,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  decoration: InputDecoration(
                                    hintText: tr('Ajouter une légende'),
                                    counterText: '',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              IconButton.filled(
                                tooltip: tr(widget.action),
                                onPressed: _busy ? null : _done,
                                icon: _busy
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.send_rounded),
                              ),
                            ],
                          ),
                  ),
                ],
              ),
      ),
    );
  }
}

class _PhotoPainter extends CustomPainter {
  const _PhotoPainter(this.photo, this.edit);
  final ui.Image photo;
  final PhotoEdit edit;

  @override
  void paint(Canvas canvas, Size size) => edit.paint(canvas, size, photo);

  @override
  bool shouldRepaint(_PhotoPainter old) =>
      old.photo != photo || old.edit != edit;
}
