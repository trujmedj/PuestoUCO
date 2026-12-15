part of 'fake_backend.dart';

/// CU-12 y CU-13: herramientas del personal y KPI (apartado 1.3.3).
mixin _GestionFake on _FakeBase {
  Future<void> bloquearPuesto(String recursoId, String motivo, DateTime hasta) async {
    requerirPersonal();
    await latencia();
    final t = ahora();
    final r = recursoOError(recursoId);
    if (!hasta.isAfter(t)) throw AppException.duracion;
    final bloqueo = Periodo(t, hasta);
    recursos[r.id] = r.copyWith(bloqueo: bloqueo, motivoBloqueo: motivo);
    // Se cancelan las reservas afectadas y se avisa a sus usuarios (sin strike).
    for (final res in reservas.values.toList()) {
      if (res.recursoId == r.id && res.estado.activa && res.periodo.solapa(bloqueo)) {
        reservas[res.id] = res.copyWith(
          estado: EstadoReserva.cancelada,
          motivo: MotivoLiberacion.bloqueo,
          finReal: t,
          pausaHasta: null,
        );
        avisar(res.usuarioId, 'Reserva cancelada',
            'El personal ha bloqueado ${r.nombre} ($motivo). Busca otro sitio en el mapa.',
            importante: true);
      }
    }
    registrarEvento('bloqueo', recursoId: r.id);
    notificar();
  }

  Future<void> desbloquearPuesto(String recursoId) async {
    requerirPersonal();
    await latencia();
    final r = recursoOError(recursoId);
    final libre = r.copyWith(bloqueo: null, motivoBloqueo: null);
    recursos[r.id] = libre;
    avisarHueco(libre);
    registrarEvento('desbloqueo', recursoId: r.id);
    notificar();
  }

  Stream<ResumenOcupacion> watchResumenOcupacion() => vigilar(_calcularResumen);

  Future<void> rellenarMapaDemo() async {
    requerirPersonal();
    notificar();
  }

  Future<void> setHorario(int aperturaMin, int cierreMin) async {
    await latencia();
    requerirPersonal();
    if (aperturaMin >= cierreMin) {
      throw const AppException('HORARIO', 'La hora de apertura tiene que ser anterior a la de cierre.');
    }
    ajustes = ajustes.conHorario(aperturaMin, cierreMin);
    registrarEvento('horario');
    notificar();
  }

  Future<void> vincularEtiqueta(String recursoId, String token) async {
    await latencia();
    requerirPersonal();
    final r = recursoOError(recursoId);
    if (!RegExp(r'^[A-Za-z0-9_-]{6,64}$').hasMatch(token)) {
      throw const AppException('TOKEN', 'El identificador de la etiqueta no es válido.');
    }
    final enUso = recursos.values.any((x) => x.token == token) || objetos.values.any((o) => o.token == token);
    if (enUso) throw AppException.etiquetaEnUso;
    recursos[r.id] = r.copyWith(token: token);
    registrarEvento('etiqueta_vinculada', recursoId: r.id);
    notificar();
  }

  ResumenOcupacion _calcularResumen() {
    final t = ahora();
    final hoy = inicioDia(t);
    final puestos = recursos.values.where((r) => r.tipo == TipoRecurso.puesto && r.activo).toList();
    final idsPuestos = {for (final p in puestos) p.id};

    // Ocupación actual por zona.
    final porZona = <String, double>{};
    final totalZona = <String, int>{};
    final usadosZona = <String, int>{};
    for (final p in puestos) {
      totalZona[p.zona] = (totalZona[p.zona] ?? 0) + 1;
      final e = estadoRecurso(p, t);
      if (e == EstadoRecurso.ocupado || e == EstadoRecurso.pausado || e == EstadoRecurso.reservado) {
        usadosZona[p.zona] = (usadosZona[p.zona] ?? 0) + 1;
      }
    }
    totalZona.forEach((z, n) => porZona[z] = (usadosZona[z] ?? 0) / n);

    // KPI de los últimos 7 días (14 para no-show y conversión).
    final desde7 = hoy.subtract(const Duration(days: 7));
    final desde14 = hoy.subtract(const Duration(days: 14));
    var creadas = 0;
    var conCheckIn = 0;
    var noShows = 0;
    var pausasIniciadas = 0;
    var pausasVencidas = 0;
    var minutosOcupados = 0;
    final porFranja = <int, int>{};
    for (final r in reservas.values) {
      if (!idsPuestos.contains(r.recursoId)) continue;
      if (r.inicio.isAfter(desde14) && r.inicio.isBefore(t)) {
        creadas++;
        if (r.checkIn != null) conCheckIn++;
        if (r.motivo == MotivoLiberacion.noShow) noShows++;
        pausasIniciadas += r.pausasUsadas;
        if (r.motivo == MotivoLiberacion.pausaVencida) pausasVencidas++;
      }
      if (r.inicio.isAfter(desde7)) {
        final tramo = tramoOcupado(r.estado.activa ? r.copyWith(finReal: t) : r);
        if (tramo != null) {
          minutosOcupados += minutosSolapados(tramo.inicio, tramo.fin, Periodo(desde7, t));
          for (var h = 8; h < 22; h++) {
            final d = tramo.inicio;
            final franja = Periodo(DateTime(d.year, d.month, d.day, h), DateTime(d.year, d.month, d.day, h + 1));
            porFranja[h] = (porFranja[h] ?? 0) + minutosSolapados(tramo.inicio, tramo.fin, franja);
          }
        }
      }
    }
    const minutosApertura = 14 * 60;
    final disponible = puestos.length * minutosApertura * 7;
    final ocupacionFranja = <int, double>{
      for (var h = 8; h < 22; h++) h: ((porFranja[h] ?? 0) / (puestos.length * 60 * 7)).clamp(0.0, 1.0).toDouble(),
    };
    return ResumenOcupacion(
      ocupacionEfectiva: disponible == 0 ? 0.0 : (minutosOcupados / disponible).clamp(0.0, 1.0).toDouble(),
      tasaNoShow: creadas == 0 ? 0.0 : noShows / creadas,
      conversion: creadas == 0 ? 0.0 : conCheckIn / creadas,
      abandonoPausas: pausasIniciadas == 0 ? 0.0 : pausasVencidas / pausasIniciadas,
      ocupacionActualPorZona: porZona,
      ocupacionPorFranja: ocupacionFranja,
      incidenciasAbiertas: incidencias.values.where((i) => i.estado == EstadoIncidencia.abierta).length,
      reservasAnalizadas: creadas,
    );
  }
}
