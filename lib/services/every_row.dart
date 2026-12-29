/// Le serveur rend mille lignes au plus par demande : on demande la suite
/// jusqu'à la dernière, sans dépasser [most].
Future<List<Map<String, dynamic>>> everyRow(
  Future<List<Map<String, dynamic>>> Function(int from, int to) page, {
  int most = 20000,
  int size = 1000,
}) async {
  final all = <Map<String, dynamic>>[];
  while (all.length < most) {
    final next = await page(all.length, all.length + size - 1);
    all.addAll(next);
    if (next.length < size) break;
  }
  return all;
}

/// De petits paquets : une adresse trop longue est refusée par le serveur.
Iterable<List<T>> packs<T>(List<T> all, int size) sync* {
  for (var i = 0; i < all.length; i += size) {
    yield all.sublist(i, i + size > all.length ? all.length : i + size);
  }
}
