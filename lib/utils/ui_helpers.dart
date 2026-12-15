import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

void showMsg(BuildContext context, String message, {bool isError = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: isError ? const Color(0xFFB3261E) : null,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

String initialsFor(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) {
    return parts.first.substring(0, 1).toUpperCase();
  }
  return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
}

String formatChatListTime(DateTime? dt) {
  if (dt == null) return '';
  final local = dt.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final msgDay = DateTime(local.year, local.month, local.day);
  final diff = today.difference(msgDay).inDays;

  if (diff == 0) {
    return DateFormat('HH:mm').format(local);
  }
  if (diff == 1) {
    return 'Hier';
  }
  return DateFormat('dd/MM/yyyy').format(local);
}

String formatDayHeader(DateTime dt) {
  final local = dt.toLocal();
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final msgDay = DateTime(local.year, local.month, local.day);
  final diff = today.difference(msgDay).inDays;

  if (diff == 0) return "Aujourd'hui";
  if (diff == 1) return 'Hier';
  return DateFormat('dd/MM/yyyy').format(local);
}
