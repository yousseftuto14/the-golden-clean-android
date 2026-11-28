import 'models.dart';

/// Limite d'affichage : Android restreint de toute façon la liste observable,
/// et le MethodChannel ne doit jamais transporter une charge utile énorme.
const int kMaxVisibleProcesses = 120;

/// Recherche instantanée, pure et déterministe : nom lisible, nom de processus,
/// package et PID. Aucune modification de la liste d'origine, aucun accès natif.
List<ProcessInfo> searchProcesses(
  Iterable<ProcessInfo> processes,
  String query, {
  int limit = kMaxVisibleProcesses,
}) {
  if (limit <= 0) return <ProcessInfo>[];
  final matches = processes.where((p) => p.matches(query)).toList();
  // Mémoire réelle décroissante, puis PID pour un ordre stable entre frames.
  matches.sort((a, b) {
    final byMemory = b.memoryMb.compareTo(a.memoryMb);
    if (byMemory != 0) return byMemory;
    return a.pid.compareTo(b.pid);
  });
  if (matches.length <= limit) return matches;
  return matches.sublist(0, limit);
}

/// Compte le nombre total d'observations distinctes (PID + nom) pour afficher
/// un récapitulatif exact, sans compter deux fois la même observation.
int distinctProcessCount(Iterable<ProcessInfo> processes) =>
    processes.map((p) => '${p.pid}:${p.name}').toSet().length;
