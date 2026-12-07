String _two(int value) => value.toString().padLeft(2, '0');

String formatDateTime(DateTime? value) {
  if (value == null) return '—';
  final d = value.toLocal();
  return '${_two(d.day)}/${_two(d.month)}/${d.year} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

String formatDate(DateTime? value) {
  if (value == null) return '—';
  final d = value.toLocal();
  return '${_two(d.day)}/${_two(d.month)}/${d.year}';
}

String formatTime(DateTime? value) {
  if (value == null) return '—';
  final d = value.toLocal();
  return '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

String formatAge(Duration? value) {
  if (value == null) return '—';
  final seconds = value.inSeconds < 0 ? 0 : value.inSeconds;
  if (seconds < 60) return 'hace ${seconds}s';
  final minutes = seconds ~/ 60;
  if (minutes < 60) return 'hace ${minutes}m ${seconds % 60}s';
  return 'hace ${minutes ~/ 60}h ${minutes % 60}m';
}
