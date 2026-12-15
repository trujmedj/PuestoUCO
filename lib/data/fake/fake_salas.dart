part of 'fake_backend.dart';

/// CU-14 a CU-17: salas de estudio de grupo.
mixin _SalasFake on _FakeBase {
  Stream<List<SalaVista>> watchSalas() => vigilar(() {
        final t = ahora();
        final limite = t.add(const Duration(hours: 48));
        final lista = <SalaVista>[];
        for (final s in recursos.values) {
          if (s.tipo != TipoRecurso.sala || !s.activo) continue;
          final ocupados = reservas.values
              .where((r) =>
                  r.recursoId == s.id && r.estado.activa && r.fin.isAfter(t) && r.inicio.isBefore(limite))
              .map((r) => r.periodo)
              .toList()
            ..sort((a, b) => a.inicio.compareTo(b.inicio));
          lista.add(SalaVista(sala: s, estado: estadoRecurso(s, t), ocupados: ocupados));
        }
        return lista;
      });

  Stream<List<ReservaSalaVista>> watchMisReservasSala() => vigilar(() {
        final uid = usuarioActualId;
        if (uid == null) return <ReservaSalaVista>[];
        final lista = <ReservaSalaVista>[];
        for (final r in reservas.values) {
          if (r.tipo != TipoRecurso.sala || !r.estado.activa) continue;
          final v = vistaReservaSala(r, uid);
          if (v != null) lista.add(v);
        }
        lista.sort((a, b) => a.reserva.inicio.compareTo(b.reserva.inicio));
        return lista;
      });

  Perfil _usuarioPorCorreo(String email) {
    final correo = email.trim().toLowerCase();
    if (!AppConfig.esCorreoInstitucional(correo)) {
      throw AppException('CORREO_NO_INSTITUCIONAL', '$correo no es un correo institucional.');
    }
    for (final p in perfiles.values) {
      if (p.email == correo) return p;
    }
    throw AppException('USUARIO_NO_ENCONTRADO', 'No hay ninguna cuenta con el correo $correo.');
  }

  Future<Reserva> reservarSala(
      String salaId, DateTime inicio, Duration duracion, List<String> invitados) async {
    final yo = requerirSesion();
    await latencia();
    final t = ahora();
    final sala = recursoOError(salaId);
    if (sala.tipo != TipoRecurso.sala) throw AppException.transicion;
    if (yo.penalizado(t)) throw AppException.penalizado;
    comprobarDuracion(inicio, duracion);
    final correos = invitados.map((e) => e.trim().toLowerCase()).where((e) => e.isNotEmpty).toSet()
      ..remove(yo.email);
    if (correos.length + 1 > sala.capacidad) throw AppException.aforo;
    final perfilesInvitados = correos.map(_usuarioPorCorreo).toList();
    final ini = inicio.isBefore(t) ? t : inicio;
    final periodo = Periodo(ini, ini.add(duracion));
    comprobarHorario(periodo);
    comprobarBloqueo(sala, periodo);
    comprobarSolape(salaId, periodo);

    final quorum = min(ajustes.quorumSala, sala.capacidad);
    final r = Reserva(
      id: nuevoId('rs'),
      usuarioId: yo.id,
      recursoId: salaId,
      tipo: TipoRecurso.sala,
      periodo: periodo,
      estado: EstadoReserva.reservado,
      creada: t,
      quorum: quorum,
    );
    reservas[r.id] = r;
    miembros.add(MiembroGrupo(
      reservaId: r.id,
      usuarioId: yo.id,
      nombre: yo.nombre,
      email: yo.email,
      estado: EstadoMiembro.aceptado,
      organizador: true,
    ));
    for (final p in perfilesInvitados) {
      _anadirInvitado(r, sala, p, yo);
    }
    registrarEvento('reserva_sala', recursoId: salaId);
    notificar();
    return r;
  }

  void _anadirInvitado(Reserva r, Recurso sala, Perfil invitado, Perfil organizador) {
    miembros.add(MiembroGrupo(
      reservaId: r.id,
      usuarioId: invitado.id,
      nombre: invitado.nombre,
      email: invitado.email,
      estado: EstadoMiembro.pendiente,
    ));
    avisar(invitado.id, 'Invitación a ${sala.nombre}',
        '${organizador.nombreCorto} te invita de ${hhmm(r.inicio)} a ${hhmm(r.fin)} (${fechaCorta(r.inicio)}).');
  }

  Future<void> invitar(String reservaId, List<String> emails) async {
    final yo = requerirSesion();
    await latencia();
    final r = reservas[reservaId];
    if (r == null || !r.estado.activa) throw AppException.transicion;
    final esOrganizador =
        miembros.any((m) => m.reservaId == r.id && m.usuarioId == yo.id && m.organizador);
    if (!esOrganizador) throw AppException.noEsTuya;
    final sala = recursoOError(r.recursoId);
    final actuales = miembros.where((m) => m.reservaId == r.id).map((m) => m.email).toSet();
    final nuevos = emails
        .map((e) => e.trim().toLowerCase())
        .where((e) => e.isNotEmpty && !actuales.contains(e))
        .toSet();
    if (actuales.length + nuevos.length > sala.capacidad) throw AppException.aforo;
    final perfilesNuevos = nuevos.map(_usuarioPorCorreo).toList();
    for (final p in perfilesNuevos) {
      _anadirInvitado(r, sala, p, yo);
    }
    notificar();
  }

  Future<void> responderInvitacion(String reservaId, bool aceptar) async {
    final yo = requerirSesion();
    await latencia();
    final i = miembros.indexWhere((m) => m.reservaId == reservaId && m.usuarioId == yo.id);
    if (i < 0) throw AppException.noMiembro;
    if (aceptar) {
      miembros[i] = miembros[i].copyWith(estado: EstadoMiembro.aceptado);
    } else {
      miembros.removeAt(i);
    }
    notificar();
  }

  /// CU-16: llegada de un miembro; si se alcanza el quórum la sala pasa a Ocupada.
  Future<void> confirmarLlegada(String reservaId) async {
    final yo = requerirSesion();
    await latencia();
    final t = ahora();
    final r = reservas[reservaId];
    if (r == null || !r.estado.activa) throw AppException.transicion;
    final i = miembros.indexWhere((m) => m.reservaId == reservaId && m.usuarioId == yo.id);
    if (i < 0) throw AppException.noMiembro;
    if (t.isBefore(r.inicio.subtract(const Duration(minutes: 10)))) {
      throw AppException('AUN_NO', 'La reserva empieza a las ${hhmm(r.inicio)}.');
    }
    if (!ajustes.enRedUniversidad) throw AppException.fueraRed;
    miembros[i] = miembros[i].copyWith(estado: EstadoMiembro.llegado, llegada: t);
    final llegadas =
        miembros.where((m) => m.reservaId == r.id && m.estado == EstadoMiembro.llegado).length;
    if (r.estado == EstadoReserva.reservado && llegadas >= r.quorum) {
      reservas[r.id] = r.copyWith(estado: EstadoReserva.ocupado, checkIn: t);
      for (final m in miembros.where((m) => m.reservaId == r.id && m.usuarioId != yo.id)) {
        avisar(m.usuarioId, 'Quórum alcanzado', 'La sala ya está confirmada para vuestro grupo.');
      }
    }
    registrarEvento('llegada_sala', recursoId: r.recursoId);
    notificar();
  }
}
