String _two(int value) => value.toString().padLeft(2, '0');

String formatDateTime(DateTime? value) {
  if (value == null) return '—';
  final d = value.toLocal();
  return '${_two(d.day)}/${_two(d.month)}/${d.year} ${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}

String formatTime(DateTime? value) {
  if (value == null) return '—';
  final d = value.toLocal();
  return '${_two(d.hour)}:${_two(d.minute)}:${_two(d.second)}';
}
