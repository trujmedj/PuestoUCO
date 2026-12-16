part of 'fake_backend.dart';

/// CU-04 a CU-11, CU-18 y CU-33. Cada método equivale a una función RPC que
/// comprueba las reglas y escribe en una única transacción.
mixin _PuestosFake on _FakeBase {
  // ---------------- Consultas ----------------
  Future<List<String>> zonas() async {
    final z = recursos.values
        .where((r) => r.tipo == TipoRecurso.puesto && r.activo)
        .map((r) => r.zona)
        .toSet()
        .toList()
      ..sort();
    return z;
  }

  Stream<List<PuestoVista>> watchPuestos(String zona) => vigilar(() {
        final t = ahora();
        final uid = usuarioActualId;
        final lista = <PuestoVista>[];
        for (final r in recursos.values) {
          if (r.tipo != TipoRecurso.puesto || !r.activo || r.zona != zona) continue;
          final vigente = reservaVigente(r.id, t);
          lista.add(PuestoVista(
            recurso: r,
            estado: estadoRecurso(r, t),
            incidenciasAbiertas: incidenciasAbiertasDe(r.id),
            esMio: vigente != null && vigente.usuarioId == uid,
          ));
        }
        lista.sort((a, b) => a.recurso.codigo.compareTo(b.recurso.codigo));
        return lista;
      });

  Stream<Reserva?> watchMiReservaPuesto() => vigilar(() {
        final uid = usuarioActualId;
        if (uid == null) return null;
        return reservaPuestoActivaDe(uid);
      });

  Future<Recurso> recurso(String recursoId) async => recursoOError(recursoId);

  Future<List<Periodo>> periodosOcupados(String recursoId, {TipoRecurso? tipo}) async {
    final t = ahora();
    final limite = t.add(const Duration(hours: 48));
    final lista = reservas.values
        .where((r) =>
            r.recursoId == recursoId && r.estado.activa && r.fin.isAfter(t) && r.inicio.isBefore(limite))
        .map((r) => r.periodo)
        .toList()
      ..sort((a, b) => a.inicio.compareTo(b.inicio));
    final rec = recursos[recursoId];
    if (rec?.bloqueo != null && rec!.bloqueo!.fin.isAfter(t)) lista.add(rec.bloqueo!);
    return lista;
  }

  Future<int> pausasHoy() async => pausasHoyDe(requerirSesion().id);

  Stream<List<Reserva>> watchHistorial() => vigilar(() {
        final uid = usuarioActualId;
        final lista = reservas.values
            .where((r) => r.usuarioId == uid && !r.estado.activa)
            .map((r) => r.copyWith(recursoNombre: recursos[r.recursoId]?.nombre))
            .toList()
          ..sort((a, b) => b.inicio.compareTo(a.inicio));
        return lista.take(50).toList();
      });

  Stream<List<Strike>> watchStrikes() => vigilar(() {
        final uid = usuarioActualId;
        final desde = ahora().subtract(ajustes.ventanaNoShows);
        final lista = strikes.where((s) => s.usuarioId == uid && s.fecha.isAfter(desde)).toList()
          ..sort((a, b) => b.fecha.compareTo(a.fecha));
        return lista;
      });

  // ---------------- Acciones ----------------

  /// reservar_puesto(): restricción de exclusión + índice una_reserva_activa.
  Future<Reserva> reservarPuesto(String recursoId, DateTime inicio, Duration duracion, {bool ahora = false}) async {
    final yo = requerirSesion();
    await latencia();
    final t = this.ahora();
    final puesto = recursoOError(recursoId);
    if (puesto.tipo != TipoRecurso.puesto) throw AppException.transicion;
    if (yo.penalizado(t)) throw AppException.penalizado;
    final ini = ahora || inicio.isBefore(t) ? t : inicio;
    comprobarDuracion(ini, duracion);
    final periodo = Periodo(ini, ini.add(duracion));
    comprobarHorario(periodo);
    comprobarBloqueo(puesto, periodo);
    if (reservaPuestoActivaDe(yo.id) != null) throw AppException.limiteReservas;
    comprobarSolape(recursoId, periodo);

    final r = Reserva(
      id: nuevoId('r'),
      usuarioId: yo.id,
      recursoId: recursoId,
      tipo: TipoRecurso.puesto,
      periodo: periodo,
      estado: EstadoReserva.reservado,
      creada: t,
    );
    reservas[r.id] = r;
    registrarEvento('reserva_creada', recursoId: recursoId, usuarioId: yo.id);
    notificar();
    return r;
  }

  /// ocupar_puesto(): reserva + check-in atómico en una sola transacción.
  Future<Reserva> ocuparPuestoAhora(String recursoId, Duration duracion) async {
    final yo = requerirSesion();
    await latencia();
    final t = ahora();
    final puesto = recursoOError(recursoId);
    if (puesto.tipo != TipoRecurso.puesto) throw AppException.transicion;
    if (yo.penalizado(t)) throw AppException.penalizado;
    if (reservaPuestoActivaDe(yo.id) != null) throw AppException.limiteReservas;
    comprobarDuracion(t, duracion);
    if (!ajustes.enRedUniversidad) throw AppException.fueraRed;
    final periodo = Periodo(t, t.add(duracion));
    comprobarHorario(periodo);
    comprobarBloqueo(puesto, periodo);
    comprobarSolape(recursoId, periodo);

    final r = Reserva(
      id: nuevoId('r'),
      usuarioId: yo.id,
      recursoId: recursoId,
      tipo: TipoRecurso.puesto,
      periodo: periodo,
      estado: EstadoReserva.ocupado,
      creada: t,
      checkIn: t,
    );
    reservas[r.id] = r;
    registrarEvento('reserva_creada', recursoId: recursoId, usuarioId: yo.id);
    registrarEvento('check_in', recursoId: recursoId, usuarioId: yo.id);
    notificar();
    return r;
  }

  /// hacer_check_in(): ventana de 15 min con el reloj del servidor y
  /// comprobación de la red de la universidad.
  Future<void> hacerCheckIn(String reservaId) async {
    final uid = requerirSesion().id;
    await latencia();
    final r = reservaPropia(reservaId, uid);
    final t = ahora();
    if (r.estado != EstadoReserva.reservado) throw AppException.transicion;
    if (t.isBefore(r.inicio)) {
      throw AppException('AUN_NO', 'Tu reserva empieza a las ${hhmm(r.inicio)}.');
    }
    if (t.isAfter(r.inicio.add(ajustes.ventanaCheckIn))) {
      procesarVencimientos();
      notificar();
      throw AppException.ventanaVencida;
    }
    if (!ajustes.enRedUniversidad) throw AppException.fueraRed;
    _maquina.siguiente(EstadoRecurso.reservado, EventoPuesto.checkIn);
    reservas[r.id] = r.copyWith(estado: EstadoReserva.ocupado, checkIn: t);
    registrarEvento('check_in', recursoId: r.recursoId);
    notificar();
  }

  Future<void> pausar(String reservaId) async {
    final uid = requerirSesion().id;
    await latencia();
    final r = reservaPropia(reservaId, uid);
    final t = ahora();
    if (r.estado != EstadoReserva.ocupado) throw AppException.transicion;
    final usadas = pausasHoyDe(r.usuarioId);
    final maquina = MaquinaEstadosPuesto(maxPausasDia: ajustes.maxPausasDia);
    try {
      maquina.siguiente(EstadoRecurso.ocupado, EventoPuesto.pausar, pausasHoy: usadas);
    } on TransicionNoPermitida {
      throw AppException.sinPausas;
    }
    final hasta = t.add(ajustes.duracionPausa);
    reservas[r.id] = r.copyWith(
      estado: EstadoReserva.pausado,
      pausaHasta: hasta.isAfter(r.fin) ? r.fin : hasta,
      pausasUsadas: r.pausasUsadas + 1,
      pausaPomodoro: false,
    );
    registrarEvento('pausa', recursoId: r.recursoId);
    notificar();
  }

  Future<void> reanudar(String reservaId) async {
    final uid = requerirSesion().id;
    await latencia();
    final r = reservaPropia(reservaId, uid);
    final t = ahora();
    if (r.estado != EstadoReserva.pausado) throw AppException.transicion;
    if (r.pausaHasta != null && !t.isBefore(r.pausaHasta!)) {
      procesarVencimientos();
      notificar();
      throw AppException.pausaVencida;
    }
    reservas[r.id] = r.copyWith(estado: EstadoReserva.ocupado, pausaHasta: null, pausaPomodoro: false);
    registrarEvento('reanudar', recursoId: r.recursoId);
    notificar();
  }

  Future<void> liberar(String reservaId) async {
    final uid = requerirSesion().id;
    await latencia();
    final r = reservaPropia(reservaId, uid);
    if (!r.estado.activa) throw AppException.transicion;
    cerrarReserva(r, MotivoLiberacion.usuario);
    notificar();
  }

  /// CU-18: amplía si la franja siguiente está libre.
  Future<void> ampliarReserva(String reservaId, Duration extra) async {
    final yo = requerirSesion();
    await latencia();
    final r = reservas[reservaId];
    if (r == null || !r.estado.activa) throw AppException.transicion;
    final esMiembro = r.usuarioId == yo.id ||
        miembros.any((m) => m.reservaId == r.id && m.usuarioId == yo.id && m.organizador);
    if (!esMiembro) throw AppException.noEsTuya;
    if (r.tipo == TipoRecurso.puesto && r.estado == EstadoReserva.reservado) {
      throw const AppException('TRANSICION', 'Haz check-in antes de ampliar la reserva.');
    }
    final cierra = ajustes.cierre(r.inicio);
    if (r.fin.add(extra).isAfter(cierra)) {
      throw AppException(
          'CIERRE', 'No se puede ampliar más allá del cierre de la biblioteca (${hhmm(cierra)}).');
    }
    final nuevo = Periodo(r.inicio, r.fin.add(extra));
    final tramo = Periodo(r.fin, r.fin.add(extra));
    try {
      comprobarSolape(r.recursoId, tramo, excluirReservaId: r.id);
      final rec = recursos[r.recursoId];
      if (rec != null) comprobarBloqueo(rec, tramo);
    } on AppException {
      throw AppException.siguienteReservada;
    }
    reservas[r.id] = r.copyWith(periodo: nuevo);
    registrarEvento('ampliar', recursoId: r.recursoId);
    notificar();
  }

  // ---------------- Incidencias (CU-33, RF-16, RF-19) ----------------

  Future<ResultadoIncidencia> reportarIncidencia({
    required String recursoId,
    required TipoIncidencia tipo,
    required bool utilizable,
    String descripcion = '',
    String? fotoPath,
  }) async {
    final yo = requerirSesion();
    await latencia();
    final rec = recursoOError(recursoId);
    // Índice único parcial: una incidencia abierta por tipo y recurso.
    for (final i in incidencias.values) {
      if (i.recursoId == recursoId && i.tipo == tipo && i.estado == EstadoIncidencia.abierta) {
        if (i.reportantes.contains(yo.id)) {
          return ResultadoIncidencia(nueva: false, confirmaciones: i.confirmaciones);
        }
        final act = i.copyWith(
          confirmaciones: i.confirmaciones + 1,
          utilizable: i.utilizable && utilizable,
          reportantes: {...i.reportantes, yo.id},
        );
        incidencias[i.id] = act;
        registrarEvento('incidencia_confirmada', recursoId: recursoId);
        notificar();
        return ResultadoIncidencia(nueva: false, confirmaciones: act.confirmaciones);
      }
    }
    final nueva = Incidencia(
      id: nuevoId('in'),
      recursoId: recursoId,
      tipo: tipo,
      apertura: ahora(),
      descripcion: descripcion.trim(),
      fotoPath: fotoPath,
      utilizable: utilizable,
      reportantes: {yo.id},
    );
    incidencias[nueva.id] = nueva;
    avisarPersonal(
      'Nueva incidencia: ${rec.codigo}',
      '${etiquetaIncidencia(tipo)}${utilizable ? '' : ' · no se puede usar. ¿Bloquear el puesto?'}',
    );
    registrarEvento('incidencia_nueva', recursoId: recursoId);
    notificar();
    return const ResultadoIncidencia(nueva: true, confirmaciones: 1);
  }

  Future<List<Incidencia>> incidenciasAbiertas(String recursoId) async => incidencias.values
      .where((i) => i.recursoId == recursoId && i.estado == EstadoIncidencia.abierta)
      .toList();

  Stream<List<IncidenciaVista>> watchIncidenciasAbiertas() => vigilar(() {
        final lista = <IncidenciaVista>[];
        for (final i in incidencias.values) {
          final r = recursos[i.recursoId];
          if (i.estado == EstadoIncidencia.abierta && r != null) {
            lista.add(IncidenciaVista(incidencia: i, recurso: r));
          }
        }
        lista.sort((a, b) => b.incidencia.apertura.compareTo(a.incidencia.apertura));
        return lista;
      });

  Future<void> resolverIncidencia(String incidenciaId) async {
    requerirPersonal();
    await latencia();
    final i = incidencias[incidenciaId];
    if (i == null) return;
    incidencias[i.id] = i.copyWith(estado: EstadoIncidencia.resuelta, cierre: ahora());
    final rec = recursos[i.recursoId];
    if (rec != null && rec.tipo == TipoRecurso.material && incidenciasAbiertasDe(rec.id) == 0) {
      recursos[rec.id] = rec.copyWith(enMantenimiento: false);
    }
    for (final uid in i.reportantes) {
      avisar(uid, 'Incidencia resuelta', '${etiquetaIncidencia(i.tipo)} en ${rec?.codigo ?? ''}: resuelta. ¡Gracias por avisar!');
    }
    registrarEvento('incidencia_resuelta', recursoId: i.recursoId);
    notificar();
  }

  Future<String?> urlFoto(String fotoPath) async => fotoPath;
}
