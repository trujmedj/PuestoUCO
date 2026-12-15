/// Utilidades de formato en español sin depender de intl.
String dosCifras(int n) => n.toString().padLeft(2, '0');

String hhmm(DateTime d) => '${dosCifras(d.hour)}:${dosCifras(d.minute)}';

/// 04:32 o 2:47:10 si pasa de una hora. Nunca negativo.
String cuentaAtras(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  final s = d.inSeconds.remainder(60);
  if (h > 0) return '$h:${dosCifras(m)}:${dosCifras(s)}';
  return '${dosCifras(m)}:${dosCifras(s)}';
}

String duracionTexto(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes.remainder(60);
  if (h == 0) return '$m min';
  if (m == 0) return '$h h';
  return '$h h $m min';
}

const diasSemanaCortos = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
const _dias = ['lun', 'mar', 'mié', 'jue', 'vie', 'sáb', 'dom'];
const _meses = [
  'ene', 'feb', 'mar', 'abr', 'may', 'jun',
  'jul', 'ago', 'sep', 'oct', 'nov', 'dic'
];

String fechaCorta(DateTime d) =>
    '${_dias[d.weekday - 1]} ${d.day} ${_meses[d.month - 1]}';

String fechaHora(DateTime d) => '${fechaCorta(d)} · ${hhmm(d)}';

bool mismoDia(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

DateTime inicioDia(DateTime d) => DateTime(d.year, d.month, d.day);

String porcentaje(double v) => '${(v * 100).round()} %';

/// 510 -> "08:30"
String hhmmDeMinutos(int minutos) => '${dosCifras(minutos ~/ 60)}:${dosCifras(minutos % 60)}';
