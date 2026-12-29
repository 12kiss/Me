import 'dart:async';

import '../ui.dart';

import '../services/campus.dart';
import '../services/live.dart';
import 'nuit.dart';

/// Relit quand l'école change, montre l'attente et l'erreur : commun à ces pages.
mixin SchoolReads<T extends StatefulWidget> on State<T> {
  bool loading = true, failed = false;

  Future<void> read();

  @override
  void initState() {
    super.initState();
    Live.school.addListener(load);
    unawaited(load());
  }

  @override
  void dispose() {
    Live.school.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    try {
      await read();
      failed = false;
    } catch (_) {
      // Une relecture ratée garde ce qui est déjà à l'écran.
      failed = loading;
    }
    if (mounted) setState(() => loading = false);
  }

  Future<bool> act(Future<dynamic> Function() action) async {
    try {
      await action();
      await load();
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(campusError(error))));
      }
      return false;
    }
  }

  Future<bool> sure(
    String title,
    String text, [
    String yes = 'Supprimer',
  ]) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(yes),
            ),
          ],
        ),
      ) ??
      false;

  Widget state(Widget Function() body) => loading
      ? const Padding(
          padding: EdgeInsets.all(48),
          child: Center(child: CircularProgressIndicator()),
        )
      : failed
      ? GlowRow(
          icon: Icons.cloud_off_rounded,
          color: Nuit.rouge,
          title: 'Chargement impossible',
          subtitle: 'Toucher pour réessayer',
          onTap: load,
        )
      : body();

  void go(Widget page) => Navigator.push(
    context,
    MaterialPageRoute<void>(builder: (_) => page),
  ).then((_) => load());
}

class SchoolEmpty extends StatelessWidget {
  const SchoolEmpty(this.icon, this.title, this.text, {super.key});
  final IconData icon;
  final String title, text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: GlowIcon(icon, color: Nuit.violet, size: 64)),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Nuit.soft),
        ),
      ],
    ),
  );
}
