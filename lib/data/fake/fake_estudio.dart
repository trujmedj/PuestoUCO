part of 'fake_backend.dart';

/// CU-29 a CU-32: estudio y recomendaciones.
mixin _EstudioFake on _FakeBase {
  Stream<EstadisticasEstudio> watchEstadisticas() => vigilar(() {
        final uid = usuarioActualId;
        return calcularEstadisticas(sesiones.where((s) => s.usuarioId == uid).toList(), ahora());
      });

  Stream<List<EntradaRanking>> watchRanking() => vigilar(() {
        final t = ahora();
        final uid = usuarioActualId;
        final lunes = inicioDia(t).subtract(Duration(days: t.weekday - 1));
        final minutos = <String, int>{};
        for (final s in sesiones) {
          if (s.inicio.isBefore(lunes)) continue;
          final p = perfiles[s.usuarioId];
          if (p == null || !p.rankingVisible) continue;
          minutos[s.usuarioId] = (minutos[s.usuarioId] ?? 0) + s.minutos;
        }
        final lista = minutos.entries
            .map((e) => EntradaRanking(
                  nombre: perfiles[e.key]!.nombreCorto,
                  minutos: e.value,
                  soyYo: e.key == uid,
                ))
            .toList()
          ..sort((a, b) => b.minutos.compareTo(a.minutos));
        return lista.take(10).toList();
      });

  Future<void> registrarSesion(int minutos, {bool pomodoro = false}) async {
    final yo = requerirSesion();
    if (minutos <= 0) return;
    sesiones.add(SesionEstudio(
      usuarioId: yo.id,
      inicio: ahora().subtract(Duration(minutes: minutos)),
      minutos: minutos,
      pomodoro: pomodoro,
    ));
    notificar();
  }

  /// RF-33: el descanso pausa el puesto sin contar como pausa del día.
  Future<void> iniciarDescansoPomodoro(String reservaId) async {
    final r = reservaPropia(reservaId);
    if (r.estado != EstadoReserva.ocupado) throw AppException.transicion;
    _maquina.siguiente(EstadoRecurso.ocupado, EventoPuesto.pausar, pomodoro: true);
    final hasta = ahora().add(ajustes.pomodoroDescanso);
    reservas[r.id] = r.copyWith(
      estado: EstadoReserva.pausado,
      pausaHasta: hasta.isAfter(r.fin) ? r.fin : hasta,
      pausaPomodoro: true,
    );
    notificar();
  }

  Future<void> terminarDescansoPomodoro(String reservaId) async {
    final r = reservaPropia(reservaId);
    if (r.estado == EstadoReserva.pausado && r.pausaPomodoro) {
      reservas[r.id] = r.copyWith(estado: EstadoReserva.ocupado, pausaHasta: null, pausaPomodoro: false);
      notificar();
    }
  }

  Future<RecomendacionesHora?> mejorHora() async {
    await latencia();
    final puestos = recursos.values.where((r) => r.tipo == TipoRecurso.puesto && r.activo);
    final zonaDe = {for (final p in puestos) p.id: p.zona};
    final porZona = <String, int>{};
    for (final p in puestos) {
      porZona[p.zona] = (porZona[p.zona] ?? 0) + 1;
    }
    final lista = reservas.values
        .where((r) => r.tipo == TipoRecurso.puesto && !r.estado.activa)
        .toList();
    return calcularMejorHora(
      reservasPuesto: lista,
      zonaDeRecurso: zonaDe,
      puestosPorZona: porZona,
      ahora: ahora(),
    );
  }

  Stream<List<AlertaHueco>> watchMisAlertas() => vigilar(() {
        final uid = usuarioActualId;
        final t = ahora();
        return alertas.values
            .where((a) => a.usuarioId == uid && a.activa && t.isBefore(a.hasta))
            .toList();
      });

  Future<void> suscribirAlerta(String zona, Set<Caracteristica> filtros) async {
    final yo = requerirSesion();
    await latencia();
    final t = ahora();
    final repetida = alertas.values.any((a) => a.usuarioId == yo.id && a.activa && a.zona == zona);
    if (repetida) {
      throw const AppException('ALERTA_REPETIDA', 'Ya tienes una alerta activa en esa zona.');
    }
    final a = AlertaHueco(
      id: nuevoId('al'),
      usuarioId: yo.id,
      zona: zona,
      filtros: filtros,
      creada: t,
      hasta: t.add(ajustes.validezAlerta),
    );
    alertas[a.id] = a;
    registrarEvento('alerta_hueco');
    notificar();
  }

  Future<void> cancelarAlerta(String alertaId) async {
    final a = alertas[alertaId];
    if (a != null) alertas[a.id] = a.desactivada();
    notificar();
  }
}
