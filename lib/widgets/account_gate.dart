import 'dart:async';

import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../services/account_service.dart';
import '../services/media_service.dart';
import '../services/notice_service.dart';
import '../utils/ui_helpers.dart';

/// Ouvre l'application, ou l'écran d'arrêt si le compte est en pause ou en suppression.
class AccountGate extends StatefulWidget {
  const AccountGate({
    super.key,
    required this.child,
    this.api = const SupabaseAccountApi(),
    this.trackPresence = true,
  });
  final Widget child;
  final AccountApi api;
  final bool trackPresence;

  @override
  State<AccountGate> createState() => _AccountGateState();
}

class _AccountGateState extends State<AccountGate> {
  final _presence = PresenceService();

  @override
  void initState() {
    super.initState();
    unawaited(AccountService.refresh(widget.api));
    if (widget.trackPresence) {
      _presence.start();
      unawaited(MediaService.clean());
      unawaited(NoticeService.start());
    }
  }

  @override
  void dispose() {
    if (widget.trackPresence) {
      _presence.stop();
      NoticeService.stop();
    }
    // Un autre compte peut se connecter ensuite sur cet appareil.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => AccountService.info.value = null,
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AccountInfo?>(
    valueListenable: AccountService.info,
    builder: (context, info, _) =>
        info == null || info.state == AccountState.active
        ? widget.child
        : AccountStoppedPage(info: info, api: widget.api),
  );
}

class AccountStoppedPage extends StatefulWidget {
  const AccountStoppedPage({super.key, required this.info, required this.api});
  final AccountInfo info;
  final AccountApi api;

  @override
  State<AccountStoppedPage> createState() => _AccountStoppedPageState();
}

class _AccountStoppedPageState extends State<AccountStoppedPage> {
  bool _busy = false;

  Future<void> _resume() async {
    setState(() => _busy = true);
    try {
      if (widget.info.state == AccountState.paused) {
        await widget.api.pause(false);
      } else {
        await widget.api.cancelDeletion();
      }
      await AccountService.refresh(widget.api);
    } catch (error) {
      if (mounted) {
        showMsg(context, AccountService.friendlyError(error), isError: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final paused = widget.info.state == AccountState.paused;
    final date = widget.info.deleteAfter;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    paused
                        ? Icons.pause_circle_outline
                        : Icons.delete_outline_rounded,
                    size: 84,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    paused
                        ? 'Votre compte est en pause'
                        : date == null
                        ? 'Suppression en cours'
                        : 'Suppression prévue le ${DateFormat('dd/MM/yyyy').format(date)}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    paused
                        ? 'Vous ne recevez plus de messages. Rien n’a été effacé.'
                        : 'Vous ne recevez plus de messages. Jusqu’à cette date, vous pouvez tout récupérer.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 28),
                  FilledButton(
                    onPressed: _busy ? null : _resume,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        paused
                            ? 'Reprendre mon compte'
                            : 'Annuler la suppression',
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: _busy ? null : widget.api.signOut,
                    child: const Text('Se déconnecter'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
