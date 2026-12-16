part of 'fake_backend.dart';

/// Tablas en memoria y lógica común (equivale a la base de datos, las
/// funciones auxiliares de PostgreSQL y la tarea procesar_vencimientos()).
class _FakeBase {
  _FakeBase({DateTime Function()? reloj, bool temporizador = true})
      : reloj = reloj ?? DateTime.now,
        _usarTemporizador = temporizador {
    if (_usarTemporizador) _iniciarTemporizador();
  }

  final DateTime Function() reloj;
  final bool _usarTemporizador;
  Timer? _timer;

  void _iniciarTemporizador() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      procesarVencimientos();
      notificar(); // refresca estados que dependen de la hora
    });
  }

  void setEnPrimerPlano(bool activo) {
    if (!_usarTemporizador) return;
    if (activo) {
      if (_timer == null) {
        procesarVencimientos();
        notificar();
        _iniciarTemporizador();
      }
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }
  final StreamController<void> _cambios = StreamController<void>.broadcast();
  final Random _rnd = Random(7);
  int _secuencia = 1000;
  final MaquinaEstadosPuesto _maquina = const MaquinaEstadosPuesto();

  Ajustes ajustes = Ajustes.normales();
  String? usuarioActualId;

  // --- Tablas ---
  final Map<String, Perfil> perfiles = {};
  final Map<String, String> contrasenas = {};
  final Map<String, Recurso> recursos = {};
  final Map<String, Reserva> reservas = {};
  final List<MiembroGrupo> miembros = [];
  final Map<String, Prestamo> prestamos = {};
  final Map<String, Incidencia> incidencias = {};
  final List<Strike> strikes = [];
  final Map<String, ObjetoPersonal> objetos = {};
  final Map<String, ObjetoEncontrado> encontrados = {};
  final List<SesionEstudio> sesiones = [];
  final Map<String, AlertaHueco> alertas = {};
  final List<Aviso> avisos = [];
  final List<Evento> eventos = [];
  final Set<String> _avisosPreviosEnviados = {};

  // --- Infraestructura ---
  DateTime ahora() => reloj();

  String nuevoId(String prefijo) => '$prefijo${_secuencia++}';

  String _tokenAleatorio(String prefijo) {
    const c = 'abcdefghijkmnpqrstuvwxyz23456789';
    final cuerpo = List.generate(10, (_) => c[_rnd.nextInt(c.length)]).join();
    return '$prefijo$cuerpo';
  }

  void notificar() {
    if (!_cambios.isClosed) _cambios.add(null);
  }

  /// Simula una suscripción Realtime: emite al suscribirse y en cada cambio.
  Stream<T> vigilar<T>(T Function() leer) {
    StreamSubscription<void>? sub;
    late final StreamController<T> c;
    c = StreamController<T>(
      onListen: () {
        c.add(leer());
        sub = _cambios.stream.listen((_) {
          if (!c.isClosed) c.add(leer());
        });
      },
      onCancel: () async {
        await sub?.cancel();
      },
    );
    return c.stream;
  }

  /// Simula la latencia de red.
  Future<void> latencia() => Future<void>.delayed(const Duration(milliseconds: 150));

  void dispose() {
    _timer?.cancel();
    _cambios.close();
  }

  // --- Sesión ---
  Perfil? get usuarioActual => usuarioActualId == null ? null : perfiles[usuarioActualId];

  Perfil requerirSesion() {
    final p = usuarioActual;
    if (p == null) throw AppException.sinSesion;
    return p;
  }

  Perfil requerirPersonal() {
    final p = requerirSesion();
    if (!p.esPersonal) throw AppException.soloPersonal;
    return p;
  }

  void registrarEvento(String tipo, {String? recursoId, String? usuarioId}) {
    final uid = usuarioId ?? usuarioActualId ?? 'anonimo';
    eventos.add(Evento(
      tipo: tipo,
      fecha: ahora(),
      usuarioSeudonimo: uid.hashCode.toRadixString(16),
      recursoId: recursoId,
    ));
  }

  void avisar(String usuarioId, String titulo, String cuerpo, {bool importante = false}) {
    avisos.add(Aviso(
      id: nuevoId('av'),
      usuarioId: usuarioId,
      titulo: titulo,
      cuerpo: cuerpo,
      fecha: ahora(),
      importante: importante,
    ));
  }

  void avisarPersonal(String titulo, String cuerpo) {
    for (final p in perfiles.values) {
      if (p.esPersonal) avisar(p.id, titulo, cuerpo);
    }
  }

  // --- Recursos y reservas ---
  Recurso recursoOError(String id) {
    final r = recursos[id];
    if (r == null || !r.activo) throw AppException.etiquetaDesconocida;
    return r;
  }

  /// [usuarioId] es el usuario capturado al enviar la petición (como el JWT).
  Reserva reservaPropia(String reservaId, [String? usuarioId]) {
    final uid = usuarioId ?? requerirSesion().id;
    final r = reservas[reservaId];
    if (r == null) throw AppException.transicion;
    if (r.usuarioId != uid) throw AppException.noEsTuya;
    return r;
  }

  Reserva? reservaVigente(String recursoId, DateTime t) {
    for (final r in reservas.values) {
      if (r.recursoId == recursoId && r.estado.activa && r.periodo.contiene(t)) return r;
    }
    return null;
  }

  EstadoRecurso estadoRecurso(Recurso r, DateTime t) {
    if (r.bloqueo != null && r.bloqueo!.contiene(t)) return EstadoRecurso.bloqueado;
    final v = reservaVigente(r.id, t);
    if (v == null) return EstadoRecurso.libre;
    return estadoDeReserva(v.estado);
  }

  int incidenciasAbiertasDe(String recursoId) => incidencias.values
      .where((i) => i.recursoId == recursoId && i.estado == EstadoIncidencia.abierta)
      .length;

  Reserva? reservaPuestoActivaDe(String usuarioId) {
    for (final r in reservas.values) {
      if (r.usuarioId == usuarioId && r.tipo == TipoRecurso.puesto && r.estado.activa) return r;
    }
    return null;
  }

  /// Equivale a la restricción de exclusión `sin_solapes` (apartado 1.4.3).
  void comprobarSolape(String recursoId, Periodo p, {String? excluirReservaId}) {
    for (final r in reservas.values) {
      if (r.recursoId == recursoId &&
          r.estado.activa &&
          r.id != excluirReservaId &&
          r.periodo.solapa(p)) {
        throw AppException.yaReservado;
      }
    }
  }

  void comprobarBloqueo(Recurso r, Periodo p) {
    if (r.bloqueo != null && r.bloqueo!.solapa(p)) throw AppException.bloqueado;
  }

  void comprobarDuracion(DateTime inicio, Duration duracion) {
    final t = ahora();
    final manana = inicioDia(t).add(const Duration(days: 2));
    if (duracion < const Duration(minutes: 15) ||
        duracion > ajustes.maxDuracionReserva ||
        !inicio.isBefore(manana) ||
        inicio.isBefore(t.subtract(const Duration(minutes: 1)))) {
      throw AppException.duracion;
    }
  }

  /// La franja tiene que caer dentro del horario de la biblioteca de ese día.
  void comprobarHorario(Periodo p) {
    final abre = ajustes.apertura(p.inicio);
    final cierra = ajustes.cierre(p.inicio);
    if (!p.inicio.isBefore(cierra)) {
      throw AppException('FUERA_HORARIO', 'La biblioteca cierra a las ${hhmm(cierra)}.');
    }
    if (p.inicio.isBefore(abre.subtract(const Duration(minutes: 1)))) {
      throw AppException('FUERA_HORARIO', 'La biblioteca abre a las ${hhmm(abre)}.');
    }
    if (p.fin.isAfter(cierra)) {
      throw AppException(
          'FUERA_HORARIO', 'La biblioteca cierra a las ${hhmm(cierra)}. Elige una duración más corta.');
    }
  }

  int pausasHoyDe(String usuarioId) {
    final hoy = ahora();
    var n = 0;
    for (final r in reservas.values) {
      if (r.usuarioId == usuarioId && mismoDia(r.inicio, hoy)) n += r.pausasUsadas;
    }
    return n;
  }

  /// Cierra una reserva y aplica sus efectos (horas de estudio, alertas).
  void cerrarReserva(Reserva r, MotivoLiberacion motivo) {
    final t = ahora();
    final EstadoReserva estado;
    if (motivo == MotivoLiberacion.usuario && r.checkIn == null) {
      estado = EstadoReserva.cancelada;
    } else if (motivo == MotivoLiberacion.finTiempo) {
      estado = EstadoReserva.finalizada;
    } else {
      estado = EstadoReserva.liberada;
    }
    final finReal = t.isBefore(r.fin) ? t : r.fin;
    final cerrada = r.copyWith(
      estado: estado,
      motivo: motivo,
      finReal: finReal,
      pausaHasta: null,
    );
    reservas[r.id] = cerrada;
    registrarEvento('reserva_${motivo.name}', recursoId: r.recursoId, usuarioId: r.usuarioId);

    if (r.tipo == TipoRecurso.puesto && r.checkIn != null) {
      final minutos = finReal.difference(r.checkIn!).inMinutes;
      if (minutos > 0) {
        sesiones.add(SesionEstudio(usuarioId: r.usuarioId, inicio: r.checkIn!, minutos: minutos));
      }
    }
    final recurso = recursos[r.recursoId];
    if (recurso != null && recurso.tipo == TipoRecurso.puesto) avisarHueco(recurso);
  }

  /// CU-31: avisa al primero de la lista de espera cuando queda un hueco.
  void avisarHueco(Recurso puesto) {
    final t = ahora();
    if (estadoRecurso(puesto, t) != EstadoRecurso.libre) return;
    final candidatas = alertas.values
        .where((a) =>
            a.activa &&
            a.zona == puesto.zona &&
            t.isBefore(a.hasta) &&
            puesto.caracteristicas.containsAll(a.filtros))
        .toList()
      ..sort((a, b) => a.creada.compareTo(b.creada));
    if (candidatas.isEmpty) return;
    final a = candidatas.first;
    alertas[a.id] = a.desactivada();
    avisar(a.usuarioId, 'Hay un puesto libre',
        'El puesto ${puesto.codigo} de la zona ${puesto.zona} acaba de quedar libre. ¡Resérvalo!',
        importante: true);
  }

  void sumarStrike(String usuarioId, MotivoStrike motivo, String codigo) {
    final t = ahora();
    strikes.add(Strike(usuarioId: usuarioId, fecha: t, motivo: motivo, recursoCodigo: codigo));
    if (motivo != MotivoStrike.noShow) return;
    // RF-18: 3 no-shows en 14 días bloquean las reservas 48 h.
    final desde = t.subtract(ajustes.ventanaNoShows);
    final noShows = strikes
        .where((s) => s.usuarioId == usuarioId && s.motivo == MotivoStrike.noShow && s.fecha.isAfter(desde))
        .length;
    final p = perfiles[usuarioId];
    if (p != null && noShows >= ajustes.noShowsParaBloqueo && !p.penalizado(t)) {
      final hasta = t.add(ajustes.bloqueoPenalizacion);
      perfiles[usuarioId] = p.copyWith(bloqueadoHasta: hasta);
      avisar(usuarioId, 'Reservas bloqueadas',
          'Has acumulado $noShows no-shows en 14 días. No podrás reservar hasta el ${fechaHora(hasta)}.',
          importante: true);
      registrarEvento('penalizacion', usuarioId: usuarioId);
    }
  }

  /// CU-10 y CU-17: lo que pg_cron ejecuta cada minuto. El reloj es siempre
  /// el del servidor (RNF-05).
  void procesarVencimientos() {
    final t = ahora();
    for (final r in reservas.values.toList()) {
      if (!r.estado.activa) continue;
      final recurso = recursos[r.recursoId];
      final codigo = recurso?.codigo ?? '';
      if (r.tipo == TipoRecurso.puesto) {
        if (r.estado == EstadoReserva.reservado && t.isAfter(r.inicio.add(ajustes.ventanaCheckIn))) {
          cerrarReserva(r, MotivoLiberacion.noShow);
          avisar(r.usuarioId, 'Reserva liberada',
              'No hiciste check-in a tiempo en el puesto $codigo. Se ha sumado un strike.',
              importante: true);
          sumarStrike(r.usuarioId, MotivoStrike.noShow, codigo);
        } else if (r.estado == EstadoReserva.pausado &&
            r.pausaHasta != null &&
            !t.isBefore(r.pausaHasta!)) {
          if (r.pausaPomodoro) {
            reservas[r.id] = r.copyWith(
                estado: EstadoReserva.ocupado, pausaHasta: null, pausaPomodoro: false);
          } else {
            cerrarReserva(r, MotivoLiberacion.pausaVencida);
            avisar(r.usuarioId, 'Pausa vencida',
                'No volviste a tiempo y el puesto $codigo se ha liberado.', importante: true);
          }
        } else if (!t.isBefore(r.fin)) {
          cerrarReserva(r, MotivoLiberacion.finTiempo);
          avisar(r.usuarioId, 'Reserva terminada', 'Ha terminado tu reserva del puesto $codigo.');
        }
      } else if (r.tipo == TipoRecurso.sala) {
        final llegadas = miembros
            .where((m) => m.reservaId == r.id && m.estado == EstadoMiembro.llegado)
            .length;
        if (r.estado == EstadoReserva.reservado &&
            t.isAfter(r.inicio.add(ajustes.ventanaQuorum)) &&
            llegadas < r.quorum) {
          cerrarReserva(r, MotivoLiberacion.sinQuorum);
          for (final m in miembros.where((m) => m.reservaId == r.id)) {
            avisar(m.usuarioId, 'Sala liberada',
                'No se alcanzó el quórum a tiempo y ${recurso?.nombre ?? 'la sala'} se ha liberado.',
                importante: true);
          }
        } else if (!t.isBefore(r.fin)) {
          cerrarReserva(r, MotivoLiberacion.finTiempo);
        }
      }
    }

    // Préstamos: reservas sin recoger y retrasos.
    for (final p in prestamos.values.toList()) {
      if (p.estado == EstadoPrestamo.reservado &&
          p.recogerAntes != null &&
          !t.isBefore(p.recogerAntes!)) {
        prestamos[p.id] = p.copyWith(estado: EstadoPrestamo.caducado);
        avisar(p.usuarioId, 'Reserva de material caducada',
            'No recogiste ${recursos[p.recursoId]?.nombre ?? 'el material'} a tiempo.');
      } else if (p.retrasado(t)) {
        final clave = 'retraso_${p.id}';
        if (_avisosPreviosEnviados.add(clave)) {
          avisar(p.usuarioId, 'Préstamo retrasado',
              'Ha vencido el plazo de ${recursos[p.recursoId]?.nombre ?? 'el material'}. Devuélvelo cuanto antes.',
              importante: true);
        }
      }
    }

    // Alertas de hueco caducadas.
    for (final a in alertas.values.toList()) {
      if (a.activa && !t.isBefore(a.hasta)) alertas[a.id] = a.desactivada();
    }

    _avisosPrevios(t);
  }

  /// RF-06: avisos 5 min antes de que venza un check-in, una pausa, una reserva
  /// o un préstamo. En el móvil real serán notificaciones locales programadas.
  void _avisosPrevios(DateTime t) {
    void quizas(String clave, DateTime vence, String usuario, String titulo, String cuerpo) {
      final queda = vence.difference(t);
      if (queda > Duration.zero && queda <= ajustes.avisoAntes && _avisosPreviosEnviados.add(clave)) {
        avisar(usuario, titulo, cuerpo, importante: true);
      }
    }

    for (final r in reservas.values) {
      if (!r.estado.activa) continue;
      final codigo = recursos[r.recursoId]?.codigo ?? '';
      switch (r.estado) {
        case EstadoReserva.reservado when r.tipo == TipoRecurso.puesto:
          if (!t.isBefore(r.inicio)) {
            quizas('ci_${r.id}', r.inicio.add(ajustes.ventanaCheckIn), r.usuarioId,
                'Vence tu check-in', 'Toca la etiqueta del puesto $codigo o perderás la reserva.');
          }
        case EstadoReserva.pausado:
          if (r.pausaHasta != null && !r.pausaPomodoro) {
            quizas('pa_${r.id}_${r.pausasUsadas}', r.pausaHasta!, r.usuarioId, 'Vence tu pausa',
                'Vuelve al puesto $codigo y toca la etiqueta para reanudar.');
          }
        case EstadoReserva.ocupado:
          quizas('fin_${r.id}_${r.fin.millisecondsSinceEpoch}', r.fin, r.usuarioId,
              'Tu reserva termina pronto', 'Puedes ampliarla si la franja siguiente está libre.');
        default:
          break;
      }
    }
    for (final p in prestamos.values) {
      if (p.estado == EstadoPrestamo.activo && p.plazo != null) {
        quizas('pr_${p.id}', p.plazo!, p.usuarioId, 'Devuelve el material',
            'Vence el plazo de ${recursos[p.recursoId]?.nombre ?? 'tu préstamo'}. Un retraso suma un strike.');
      }
    }
  }

  // --- Ajustes (AjustesRepository) ---
  Ajustes get ajustesActuales => ajustes;

  Stream<Ajustes> watchAjustes() => vigilar(() => ajustes);

  Future<void> setModoDemo(bool demo) async {
    ajustes = (demo
            ? Ajustes.demo(enRedUniversidad: ajustes.enRedUniversidad)
            : Ajustes.normales(enRedUniversidad: ajustes.enRedUniversidad))
        .conHorario(ajustes.aperturaMin, ajustes.cierreMin);
    notificar();
  }

  Future<void> setEnRedUniversidad(bool enRed) async {
    ajustes = ajustes.conRed(enRed);
    notificar();
  }

  // --- Avisos (AvisosRepository) ---
  Stream<List<Aviso>> watchAvisos() => vigilar(() {
        final uid = usuarioActualId;
        final lista = avisos.where((a) => a.usuarioId == uid).toList()
          ..sort((a, b) => b.fecha.compareTo(a.fecha));
        return lista;
      });

  Future<void> marcarLeidos() async {
    final uid = usuarioActualId;
    for (var i = 0; i < avisos.length; i++) {
      if (avisos[i].usuarioId == uid && !avisos[i].leido) avisos[i] = avisos[i].leidoCopia();
    }
    notificar();
  }

  // --- Inicio (InicioRepository) ---
  Stream<ResumenInicio> watchResumenInicio() => vigilar(() {
        final t = ahora();
        final uid = usuarioActualId;
        var puestosLibres = 0;
        var salasLibres = 0;
        var material = 0;
        for (final r in recursos.values) {
          if (!r.activo) continue;
          switch (r.tipo) {
            case TipoRecurso.puesto:
              if (estadoRecurso(r, t) == EstadoRecurso.libre) puestosLibres++;
            case TipoRecurso.sala:
              if (estadoRecurso(r, t) == EstadoRecurso.libre) salasLibres++;
            case TipoRecurso.material:
              if (estadoMaterial(r, prestamos.values, t) == EstadoMaterial.disponible) material++;
          }
        }
        final misObjetos = objetos.values.where((o) => o.duenoId == uid).toList();
        final stats = calcularEstadisticas(sesiones.where((s) => s.usuarioId == uid).toList(), t);
        return ResumenInicio(
          puestosLibres: puestosLibres,
          salasLibres: salasLibres,
          materialDisponible: material,
          misObjetos: misObjetos.length,
          objetosPerdidos: misObjetos.where((o) => o.perdido).length,
          rachaDias: stats.rachaDias,
          minutosSemana: stats.minutosSemana,
          avisosNoLeidos: avisos.where((a) => a.usuarioId == uid && !a.leido).length,
          incidenciasAbiertas:
              incidencias.values.where((i) => i.estado == EstadoIncidencia.abierta).length,
        );
      });

  // --- Etiquetas (EtiquetasRepository) ---
  Future<ContextoEtiqueta> contextoEtiqueta(String token) async {
    await latencia();
    final t = ahora();
    final yo = usuarioActual;

    for (final o in objetos.values) {
      if (o.token == token) {
        return ContextoObjeto(
          token: token,
          ficha: FichaPublica(
              nombre: o.nombre, categoria: o.categoria, perdido: o.perdido, descripcion: o.descripcion),
          esMio: yo != null && o.duenoId == yo.id,
          rol: yo?.rol,
        );
      }
    }

    Recurso? recurso;
    for (final r in recursos.values) {
      if (r.token == token && r.activo) {
        recurso = r;
        break;
      }
    }
    if (recurso == null) throw AppException.etiquetaDesconocida;
    if (yo == null) throw AppException.sinSesion;

    final estado = estadoRecurso(recurso, t);
    Reserva? miaAqui;
    for (final r in reservas.values) {
      if (r.recursoId == recurso.id && r.usuarioId == yo.id && r.estado.activa && t.isBefore(r.fin)) {
        if (miaAqui == null || r.inicio.isBefore(miaAqui.inicio)) miaAqui = r;
      }
    }
    final otraPuesto = reservaPuestoActivaDe(yo.id);

    ReservaSalaVista? miSala;
    if (recurso.tipo == TipoRecurso.sala) {
      for (final r in reservas.values) {
        if (r.recursoId != recurso.id || !r.estado.activa) continue;
        final ventana = Periodo(r.inicio.subtract(const Duration(minutes: 10)), r.fin);
        if (!ventana.contiene(t)) continue;
        final vista = vistaReservaSala(r, yo.id);
        if (vista != null) {
          miSala = vista;
          break;
        }
      }
    }

    Prestamo? miPrestamo;
    if (recurso.tipo == TipoRecurso.material) {
      for (final p in prestamos.values) {
        if (p.recursoId != recurso.id || p.usuarioId != yo.id) continue;
        final vigente = p.estado == EstadoPrestamo.activo ||
            p.estado == EstadoPrestamo.pendienteRevision ||
            (p.estado == EstadoPrestamo.reservado && p.recogerAntes != null && t.isBefore(p.recogerAntes!));
        if (vigente) miPrestamo = p;
      }
    }

    registrarEvento('escaneo', recursoId: recurso.id);
    return ContextoRecurso(
      token: token,
      recurso: recurso,
      estado: estado,
      rol: yo.rol,
      penalizado: yo.penalizado(t),
      pausasHoy: pausasHoyDe(yo.id),
      miReservaAqui: recurso.tipo == TipoRecurso.puesto ? miaAqui : null,
      tengoOtraReservaPuesto: otraPuesto != null && otraPuesto.recursoId != recurso.id,
      miSalaAqui: miSala,
      estadoMaterial:
          recurso.tipo == TipoRecurso.material ? estadoMaterial(recurso, prestamos.values, t) : null,
      miPrestamo: miPrestamo,
      incidenciasAbiertas: incidenciasAbiertasDe(recurso.id),
    );
  }

  List<EtiquetaDemo> etiquetasDemo() {
    String url(String id) => AppConfig.urlEtiqueta(recursos[id]?.token ?? 'desconocido');
    String urlObjeto(String id) => AppConfig.urlEtiqueta(objetos[id]?.token ?? 'desconocido');
    return [
      EtiquetaDemo('Puesto B-14', 'Puesto · Zona B', url('p_B-14')),
      EtiquetaDemo('Puesto A-07', 'Puesto con incidencia abierta', url('p_A-07')),
      EtiquetaDemo('Puesto B-02', 'Puesto (puede estar ocupado)', url('p_B-02')),
      EtiquetaDemo('Sala de grupo 1', 'Sala · Planta 1', url('s_1')),
      EtiquetaDemo('Portátil Dell 14"', 'Material de préstamo', url('m_021')),
      EtiquetaDemo('Calculadora Casio', 'Material de préstamo', url('m_008')),
      for (final o in objetos.values.where((o) => o.duenoId == usuarioActualId).take(1))
        EtiquetaDemo(o.nombre, 'Tu objeto personal', urlObjeto(o.id)),
      EtiquetaDemo('Estuche negro', 'Objeto perdido de otra persona', urlObjeto('o_estuche')),
      const EtiquetaDemo('Etiqueta de otro sistema', 'URL ajena: debe rechazarse', 'https://ejemplo.com/tag/123'),
    ];
  }

  /// Vista de una reserva de sala para un miembro concreto (null si no lo es).
  ReservaSalaVista? vistaReservaSala(Reserva r, String usuarioId) {
    final lista = miembros.where((m) => m.reservaId == r.id).toList();
    MiembroGrupo? yo;
    for (final m in lista) {
      if (m.usuarioId == usuarioId) yo = m;
    }
    final sala = recursos[r.recursoId];
    if (yo == null || sala == null) return null;
    lista.sort((a, b) {
      if (a.organizador != b.organizador) return a.organizador ? -1 : 1;
      return a.nombre.compareTo(b.nombre);
    });
    return ReservaSalaVista(reserva: r, sala: sala, miembros: lista, yo: yo);
  }
}
