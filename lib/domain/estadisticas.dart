import '../core/formato.dart';
import 'modelos.dart';

/// Cálculos puros de estudio y ocupación (CU-13, CU-30, CU-32, apartado 1.3.3).

EstadisticasEstudio calcularEstadisticas(List<SesionEstudio> sesiones, DateTime ahora) {
  final hoy = inicioDia(ahora);
  final lunes = hoy.subtract(Duration(days: hoy.weekday - 1));
  final porDia = List<int>.filled(7, 0);
  var semana = 0;
  var total = 0;
  final diasConEstudio = <DateTime>{};
  var madrugador = false;
  var pomodoros = 0;
  for (final s in sesiones) {
    total += s.minutos;
    final dia = inicioDia(s.inicio);
    if (s.minutos > 0) diasConEstudio.add(dia);
    if (!dia.isBefore(lunes) && !dia.isAfter(hoy)) {
      porDia[s.inicio.weekday - 1] += s.minutos;
      semana += s.minutos;
    }
    if (s.inicio.hour < 9) madrugador = true;
    if (s.pomodoro) pomodoros++;
  }
  final racha = calcularRacha(diasConEstudio, hoy);
  final insignias = <String>[
    if (madrugador) 'Madrugador',
    if (racha >= 3) 'Racha 3',
    if (racha >= 5) 'Racha 5',
    if (pomodoros > 0) 'Primer pomodoro',
    if (total >= 600) '10 horas',
    if (total >= 3000) '50 horas',
  ];
  return EstadisticasEstudio(
    minutosSemana: semana,
    rachaDias: racha,
    minutosPorDia: porDia,
    insignias: insignias,
    totalMinutos: total,
    sesiones: sesiones.length,
  );
}

/// Días seguidos con estudio que terminan hoy o ayer.
int calcularRacha(Set<DateTime> dias, DateTime hoy) {
  var dia = inicioDia(hoy);
  if (!dias.contains(dia)) {
    dia = dia.subtract(const Duration(days: 1));
    if (!dias.contains(dia)) return 0;
  }
  var racha = 0;
  while (dias.contains(dia)) {
    racha++;
    dia = DateTime(dia.year, dia.month, dia.day - 1);
  }
  return racha;
}

/// Minutos de [desde, hasta) que caen dentro de [franja].
int minutosSolapados(DateTime desde, DateTime hasta, Periodo franja) {
  final ini = desde.isAfter(franja.inicio) ? desde : franja.inicio;
  final fin = hasta.isBefore(franja.fin) ? hasta : franja.fin;
  if (!fin.isAfter(ini)) return 0;
  return fin.difference(ini).inMinutes;
}

/// Tramo en que el puesto estuvo realmente ocupado (con check-in).
Periodo? tramoOcupado(Reserva r) {
  if (r.checkIn == null) return null;
  final fin = r.finReal ?? r.fin;
  if (!fin.isAfter(r.checkIn!)) return null;
  return Periodo(r.checkIn!, fin);
}

/// Ocupación media por zona y hora en los mismos días de la semana de las
/// últimas 4 semanas (media móvil, CU-32). Devuelve null si hay menos de dos
/// semanas de datos.
RecomendacionesHora? calcularMejorHora({
  required List<Reserva> reservasPuesto,
  required Map<String, String> zonaDeRecurso,
  required Map<String, int> puestosPorZona,
  required DateTime ahora,
  int horaApertura = 8,
  int horaCierre = 22,
}) {
  if (reservasPuesto.isEmpty) return null;
  final hoy = inicioDia(ahora);
  final masAntigua = reservasPuesto
      .map((r) => r.inicio)
      .reduce((a, b) => a.isBefore(b) ? a : b);
  if (hoy.difference(inicioDia(masAntigua)).inDays < 14) return null;

  final dias = [
    for (var semana = 1; semana <= 4; semana++)
      DateTime(hoy.year, hoy.month, hoy.day - 7 * semana),
  ];
  final ocupacion = <String, Map<int, double>>{};
  for (final zona in puestosPorZona.keys) {
    final porHora = <int, double>{};
    final n = puestosPorZona[zona]!;
    for (var h = horaApertura; h < horaCierre; h++) {
      var suma = 0.0;
      var diasConDatos = 0;
      for (final d in dias) {
        final franja = Periodo(
          DateTime(d.year, d.month, d.day, h),
          DateTime(d.year, d.month, d.day, h + 1),
        );
        var minutos = 0;
        var hayDatos = false;
        for (final r in reservasPuesto) {
          if (zonaDeRecurso[r.recursoId] != zona) continue;
          if (!mismoDia(r.inicio, d)) continue;
          hayDatos = true;
          final t = tramoOcupado(r);
          if (t != null) minutos += minutosSolapados(t.inicio, t.fin, franja);
        }
        if (hayDatos) {
          diasConDatos++;
          suma += (minutos / (60 * n)).clamp(0.0, 1.0);
        }
      }
      porHora[h] = diasConDatos == 0 ? 0.0 : suma / diasConDatos;
    }
    ocupacion[zona] = porHora;
  }

  final candidatas = <Recomendacion>[];
  ocupacion.forEach((zona, horas) {
    horas.forEach((h, occ) {
      // Solo franjas futuras de hoy, o todas si ya ha cerrado.
      if (ahora.hour >= horaCierre - 1 || h >= ahora.hour) {
        candidatas.add(Recomendacion(zona: zona, hora: h, probabilidadLibre: 1 - occ));
      }
    });
  });
  candidatas.sort((a, b) => b.probabilidadLibre.compareTo(a.probabilidadLibre));
  return RecomendacionesHora(mejores: candidatas.take(3).toList(), ocupacion: ocupacion);
}
