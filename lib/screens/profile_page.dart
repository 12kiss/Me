import '../widgets/colombe_avatar.dart';
import '../services/avatar_design_service.dart';

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/supabase_config.dart';
import '../services/app_update_service.dart';
import '../services/language_service.dart';
import '../utils/ui_helpers.dart';
import '../widgets/nuit.dart';
import 'account_page.dart';
import 'ai_assistant_page.dart';
import 'notices_page.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.onTools});
  final VoidCallback? onTools;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _nameController = TextEditingController();
  final _statusController = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _savingStatus = false;
  bool _uploadingAvatar = false;
  String _displayName = '';
  String _email = '';
  String? _avatarUrl;
  int? _avatarDesign;
  String _presenceStatus = 'available';
  bool _checkingForUpdates = false;
  bool _downloadingUpdate = false;
  double? _updateProgress;
  AppUpdateInfo? _updateInfo;
  String _installedVersion = '—';
  String? _updateMessage;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    if (!kIsWeb) _checkForUpdates();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _statusController.dispose();
    super.dispose();
  }

  Future<void> _loadProfile() async {
    final user = supabase.auth.currentUser;
    if (user == null) return;
    _email = user.email ?? '';

    try {
      final row = await supabase
          .from('profiles')
          .select('display_name, avatar_url, status_text, presence_status')
          .eq('id', user.id)
          .maybeSingle();

      final metaName = user.userMetadata?['display_name']?.toString() ?? '';
      final name = (row?['display_name']?.toString().trim().isNotEmpty ?? false)
          ? row!['display_name'].toString().trim()
          : (metaName.isNotEmpty ? metaName : _email.split('@').first);
      final designs = await AvatarDesignService.load();
      final avatarUrl = row?['avatar_url']?.toString();
      final statusText = row?['status_text']?.toString() ?? '';
      final presenceStatus = row?['presence_status']?.toString() ?? 'available';

      if (mounted) {
        setState(() {
          _displayName = name;
          _nameController.text = name;
          _avatarUrl = avatarUrl;
          _avatarDesign = designs[user.id];
          _statusController.text = statusText;
          _presenceStatus = presenceStatus;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _displayName = _email.split('@').first;
          _nameController.text = _displayName;
          _avatarUrl = null;
          _statusController.clear();
          _presenceStatus = 'available';
          _loading = false;
        });
      }
    }
  }

  Future<void> _saveName() async {
    final newName = _nameController.text.trim();
    if (newName.isEmpty || _saving) return;
    final user = supabase.auth.currentUser;
    if (user == null) return;

    setState(() => _saving = true);
    try {
      await supabase
          .from('profiles')
          .update({'display_name': newName})
          .eq('id', user.id);

      if (mounted) {
        setState(() => _displayName = newName);
        showMsg(context, 'Nom du profil mis à jour.');
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Impossible de modifier le nom pour le moment.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String get _presenceLabel => switch (_presenceStatus) {
    'busy' => 'Occupé',
    'away' => 'Absent',
    _ => 'Disponible',
  };

  Future<void> _saveStatus() async {
    if (_savingStatus) return;
    final user = supabase.auth.currentUser;
    if (user == null) return;

    setState(() => _savingStatus = true);
    try {
      await supabase
          .from('profiles')
          .update({
            'status_text': _statusController.text.trim().isEmpty
                ? null
                : _statusController.text.trim(),
            'presence_status': _presenceStatus,
          })
          .eq('id', user.id);

      if (mounted) showMsg(context, 'Statut mis à jour.');
    } catch (_) {
      if (mounted) {
        showMsg(context, 'Impossible de modifier le statut.', isError: true);
      }
    } finally {
      if (mounted) setState(() => _savingStatus = false);
    }
  }

  String? _oldAvatarPath(String? url, String userId) {
    if (url == null) return null;
    final uri = Uri.tryParse(url);
    final parts = uri?.pathSegments;
    if (parts == null) return null;
    final bucketIndex = parts.indexOf('profile-photos');
    if (bucketIndex < 0 || bucketIndex + 3 != parts.length) return null;
    final path = parts.sublist(bucketIndex + 1).join('/');
    return path.startsWith('$userId/') ? path : null;
  }

  Future<void> _pickAndUploadAvatar() async {
    if (_uploadingAvatar) return;
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp'],
      );
      if (files.isEmpty) return;

      final file = files.single;
      final bytes = await file.readAsBytes();
      if (bytes.lengthInBytes > 5 * 1024 * 1024) {
        if (mounted) {
          showMsg(context, 'La photo doit faire 5 Mo maximum.', isError: true);
        }
        return;
      }

      final extension = (file.extension ?? '').toLowerCase();
      final contentType = switch (extension) {
        'jpg' || 'jpeg' => 'image/jpeg',
        'png' => 'image/png',
        'webp' => 'image/webp',
        _ => null,
      };
      if (contentType == null) {
        if (mounted) {
          showMsg(
            context,
            'Choisissez une image JPG, PNG ou WebP.',
            isError: true,
          );
        }
        return;
      }

      final user = supabase.auth.currentUser;
      if (user == null) return;
      setState(() => _uploadingAvatar = true);

      final path =
          '${user.id}/${DateTime.now().millisecondsSinceEpoch}.$extension';
      final storage = supabase.storage.from('profile-photos');
      await storage.uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: contentType),
      );
      final newUrl = storage.getPublicUrl(path);
      try {
        await supabase
            .from('profiles')
            .update({'avatar_url': newUrl, 'avatar_design': null})
            .eq('id', user.id);
      } catch (_) {
        await storage.remove([path]);
        rethrow;
      }

      final oldPath = _oldAvatarPath(_avatarUrl, user.id);
      if (oldPath != null && oldPath != path) {
        try {
          await storage.remove([oldPath]);
        } catch (_) {
          // L’ancienne photo reste affichée jusqu’à la prochaine mise à jour.
        }
      }
      if (mounted) {
        setState(() {
          _avatarUrl = newUrl;
          _avatarDesign = null;
        });
        showMsg(context, 'Photo de profil mise à jour.');
      }
    } on StorageException catch (error) {
      if (mounted) {
        showMsg(
          context,
          'Téléversement refusé : ${error.message}',
          isError: true,
        );
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Impossible de mettre à jour la photo.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  Future<void> _checkForUpdates() async {
    if (_checkingForUpdates || !mounted) return;
    setState(() {
      _checkingForUpdates = true;
      _updateMessage = null;
    });
    try {
      final info = await AppUpdateService.checkForUpdates();
      if (!mounted) return;
      setState(() {
        _updateInfo = info;
        _installedVersion = info.currentVersion;
        _updateMessage = info.isUpdateAvailable
            ? 'La version ${info.latestVersion} est disponible.'
            : 'Votre application est à jour.';
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _updateInfo = null;
          _updateMessage = 'Vérification impossible. Réessayez quand Internet sera disponible.';
        });
      }
    } finally {
      if (mounted) setState(() => _checkingForUpdates = false);
    }
  }

  Future<void> _downloadAndInstallUpdate() async {
    final info = _updateInfo;
    if (info == null || !info.isUpdateAvailable || _downloadingUpdate) return;
    setState(() {
      _downloadingUpdate = true;
      _updateProgress = 0;
      _updateMessage = 'Téléchargement sécurisé de la mise à jour…';
    });
    try {
      final file = await AppUpdateService.downloadUpdate(
        info,
        onProgress: (received, total) {
          if (!mounted || total <= 0) return;
          final progress = (received / total).clamp(0.0, 1.0);
          if (_updateProgress == null ||
              progress - _updateProgress! >= 0.02 ||
              progress == 1) {
            setState(() => _updateProgress = progress);
          }
        },
      );
      if (Platform.isAndroid) {
        await AppUpdateService.openAndroidInstaller(file);
        if (mounted) {
          showMsg(
            context,
            'L’installateur Android s’ouvre. Confirmez la mise à jour si le système le demande.',
          );
        }
      } else if (Platform.isWindows) {
        await AppUpdateService.startWindowsUpdate(file);
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'La mise à jour n’a pas pu être installée. Réessayez depuis la page Profil.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingUpdate = false);
    }
  }

  Future<void> _chooseAvatarDesign() async {
    final choice = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Choisir un avatar'),
        content: SizedBox(
          width: 360,
          child: GridView.builder(
            shrinkWrap: true,
            itemCount: avatarDesigns.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              childAspectRatio: .85,
            ),
            itemBuilder: (context, i) => InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.pop(context, i),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  ColombeAvatar(
                    name: avatarDesigns[i].label,
                    design: i,
                    radius: 26,
                  ),
                  const SizedBox(height: 5),
                  Text(
                    avatarDesigns[i].label,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Annuler'),
          ),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    try {
      await AvatarDesignService.save(choice);
      if (mounted) {
        setState(() => _avatarDesign = choice);
        showMsg(context, 'Avatar enregistré.');
      }
    } catch (_) {
      if (mounted) {
        showMsg(
          context,
          'Avatar non enregistré. Vérifiez la migration Supabase.',
          isError: true,
        );
      }
    }
  }

  void _openAccount() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AccountPage(
        displayName: _displayName,
        onNameChanged: (name) {
          if (!mounted) return;
          setState(() {
            _displayName = name;
            _nameController.text = name;
          });
        },
      ),
    ),
  );

  Future<void> _signOut() async {
    await supabase.auth.signOut();
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const GlowTitle('Mon profil')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.symmetric(
                vertical: 8,
                horizontal: math.max(
                  16,
                  (MediaQuery.sizeOf(context).width - 900) / 2,
                ),
              ),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: Nuit.carte,
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: const Color(0x59FFFFFF)),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        'Profil Colombe',
                        style: TextStyle(
                          fontSize: 18,
                          letterSpacing: 2,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (_uploadingAvatar)
                        const SizedBox.square(
                          dimension: 108,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else
                        ColombeAvatar(
                          name: _displayName,
                          photoUrl: _avatarUrl,
                          design: _avatarDesign,
                          radius: 54,
                        ),
                      const SizedBox(height: 10),
                      Text(
                        _displayName,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(_email, textAlign: TextAlign.center),
                      const SizedBox(height: 4),
                      Text(
                        _statusController.text.trim().isEmpty
                            ? _presenceLabel
                            : '$_presenceLabel · ${_statusController.text.trim()}',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 14),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFF4C1D95),
                        ),
                        onPressed: _openAccount,
                        child: const Text('Modifier mon compte'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Mon espace',
                  style: TextStyle(
                    color: Nuit.soft,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                GlowGrid(
                  children: [
                    GlowTile(
                      icon: Icons.photo_camera_rounded,
                      color: Nuit.rose,
                      title: 'Ma photo',
                      subtitle: 'Changer la photo',
                      onTap: _uploadingAvatar ? null : _pickAndUploadAvatar,
                    ),
                    GlowTile(
                      icon: Icons.face_rounded,
                      color: Nuit.orange,
                      title: 'Mon avatar',
                      subtitle: '12 modèles',
                      onTap: _chooseAvatarDesign,
                    ),
                    GlowTile(
                      icon: Icons.smart_toy_rounded,
                      color: Nuit.cyan,
                      title: 'Assistant IA',
                      subtitle: 'Ton tuteur',
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AiAssistantPage(),
                        ),
                      ),
                    ),
                    if (widget.onTools != null)
                      GlowTile(
                        icon: Icons.apps_rounded,
                        color: Nuit.vert,
                        title: 'Outils',
                        subtitle: 'Cours, agenda, appels',
                        onTap: widget.onTools,
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text(
                  'Réglages',
                  style: TextStyle(
                    color: Nuit.soft,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                GlowRow(
                  icon: Icons.manage_accounts_rounded,
                  color: Nuit.cyan,
                  title: 'Mon compte',
                  subtitle: 'Nom, numéro, e-mail, suppression',
                  onTap: _openAccount,
                ),
                GlowRow(
                  icon: Icons.notifications_rounded,
                  color: Nuit.rose,
                  title: 'Notifications',
                  subtitle: 'Choisir ce qui me prévient',
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const NoticeSettingsPage(),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ValueListenableBuilder<Locale>(
                  valueListenable: LanguageService.locale,
                  builder: (context, locale, _) => ListTile(
                    leading: const Icon(Icons.language),
                    title: Text(translate(context, 'Langue')),
                    trailing: DropdownButton<String>(
                      value: locale.languageCode,
                      items: [
                        for (final language
                            in LanguageService.languages.entries)
                          DropdownMenuItem(
                            value: language.key,
                            child: Text(language.value),
                          ),
                      ],
                      onChanged: (code) {
                        if (code != null) LanguageService.setLanguage(code);
                      },
                    ),
                  ),
                ),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Nom affiché',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF5CE1F2),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _nameController,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            border: OutlineInputBorder(),
                            hintText: 'Votre nom',
                          ),
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _saving ? null : _saveName,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF5CE1F2),
                          ),
                          icon: _saving
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.save_outlined),
                          label: const Text('Enregistrer'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Statut et disponibilité',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF5CE1F2),
                          ),
                        ),
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          initialValue: _presenceStatus,
                          decoration: const InputDecoration(
                            labelText: 'Disponibilité',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'available',
                              child: Text('Disponible'),
                            ),
                            DropdownMenuItem(
                              value: 'busy',
                              child: Text('Occupé'),
                            ),
                            DropdownMenuItem(
                              value: 'away',
                              child: Text('Absent'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _presenceStatus = value);
                            }
                          },
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _statusController,
                          maxLength: 80,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: const InputDecoration(
                            labelText: 'Message de statut',
                            hintText: 'Ex. : Disponible pour étudier',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _savingStatus ? null : _saveStatus,
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF5CE1F2),
                          ),
                          icon: _savingStatus
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.check),
                          label: const Text('Enregistrer le statut'),
                        ),
                      ],
                    ),
                  ),
                ),
                Card(
                  child: const ListTile(
                    leading: CircleAvatar(
                      backgroundColor: Color(0xFF26307A),
                      child: Text(appEmoji, style: TextStyle(fontSize: 20)),
                    ),
                    title: Text(defaultGroupName),
                    subtitle: Text(
                      'Annonces de la direction · liste des membres protégée',
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                if (!kIsWeb)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.system_update_alt,
                                color: Color(0xFF5CE1F2),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Mise à jour de COLOMBE',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF5CE1F2),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text('Version installée : $_installedVersion'),
                          if (_updateInfo?.isUpdateAvailable ?? false)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Nouvelle version ${_updateInfo!.latestVersion} disponible.',
                                style: const TextStyle(
                                  color: Color(0xFF5CE1F2),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (_updateMessage != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                _updateMessage!,
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                            ),
                          if (_downloadingUpdate) ...[
                            const SizedBox(height: 12),
                            LinearProgressIndicator(value: _updateProgress),
                            const SizedBox(height: 6),
                            Text(
                              _updateProgress == null
                                  ? 'Téléchargement…'
                                  : 'Téléchargement ${(_updateProgress! * 100).round()} %',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ],
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _checkingForUpdates || _downloadingUpdate
                                ? null
                                : _checkForUpdates,
                            icon: _checkingForUpdates
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.refresh),
                            label: Text(
                              _checkingForUpdates
                                  ? 'Recherche…'
                                  : 'Rechercher une mise à jour',
                            ),
                          ),
                          if (_updateInfo?.isUpdateAvailable ?? false)
                            FilledButton.icon(
                              onPressed: _downloadingUpdate
                                  ? null
                                  : _downloadAndInstallUpdate,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF5CE1F2),
                              ),
                              icon: const Icon(Icons.download),
                              label: Text(
                                _downloadingUpdate
                                    ? 'Mise à jour en cours…'
                                    : Platform.isWindows
                                    ? 'Télécharger et redémarrer'
                                    : 'Télécharger et installer',
                              ),
                            ),
                          if (Platform.isAndroid)
                            const Text(
                              'Android demandera de confirmer l’installation.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                OutlinedButton.icon(
                  onPressed: _signOut,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFF8A93),
                    side: const BorderSide(color: Color(0xFFFF8A93)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  icon: const Icon(Icons.logout),
                  label: const Text('Se déconnecter'),
                ),
              ],
            ),
    );
  }
}
