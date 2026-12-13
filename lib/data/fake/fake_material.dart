part of 'fake_backend.dart';

/// CU-19 a CU-24: préstamo de material.
mixin _MaterialFake on _FakeBase {
  Stream<List<MaterialVista>> watchCatalogo() => vigilar(() {
        final t = ahora();
        final uid = usuarioActualId;
        final lista = <MaterialVista>[];
        for (final r in recursos.values) {
          if (r.tipo != TipoRecurso.material || !r.activo) continue;
          lista.add(MaterialVista(
            recurso: r,
            estado: estadoMaterial(r, prestamos.values, t),
            miPrestamo: _prestamoVigente(r.id, uid),
          ));
        }
        lista.sort((a, b) => a.recurso.nombre.compareTo(b.recurso.nombre));
        return lista;
      });

  Prestamo? _prestamoVigente(String recursoId, String? usuarioId) {
    if (usuarioId == null) return null;
    final t = ahora();
    for (final p in prestamos.values) {
      if (p.recursoId != recursoId || p.usuarioId != usuarioId) continue;
      if (p.estado == EstadoPrestamo.activo || p.estado == EstadoPrestamo.pendienteRevision) return p;
      if (p.estado == EstadoPrestamo.reservado && p.recogerAntes != null && t.isBefore(p.recogerAntes!)) {
        return p;
      }
    }
    return null;
  }

  Stream<List<PrestamoVista>> watchMisPrestamos() => vigilar(() {
        final uid = usuarioActualId;
        final lista = <PrestamoVista>[];
        for (final r in recursos.values) {
          if (r.tipo != TipoRecurso.material) continue;
          final p = _prestamoVigente(r.id, uid);
          if (p != null) lista.add(PrestamoVista(prestamo: p, recurso: r));
        }
        return lista;
      });

  bool _tieneRetrasos(String usuarioId) {
    final t = ahora();
    return prestamos.values.any((p) => p.usuarioId == usuarioId && p.retrasado(t));
  }

  Future<void> reservarMaterial(String recursoId) async {
    final yo = requerirSesion();
    await latencia();
    final t = ahora();
    final r = recursoOError(recursoId);
    if (_tieneRetrasos(yo.id)) throw AppException.prestamoRetrasado;
    if (estadoMaterial(r, prestamos.values, t) != EstadoMaterial.disponible) {
      throw AppException.noDisponible;
    }
    final p = Prestamo(
      id: nuevoId('pr'),
      recursoId: recursoId,
      usuarioId: yo.id,
      estado: EstadoPrestamo.reservado,
      creado: t,
      recogerAntes: t.add(ajustes.reservaMaterial),
    );
    prestamos[p.id] = p;
    registrarEvento('material_reservado', recursoId: recursoId);
    notificar();
  }

  Future<void> cancelarReservaMaterial(String prestamoId) async {
    final yo = requerirSesion();
    await latencia();
    final p = prestamos[prestamoId];
    if (p == null || p.usuarioId != yo.id || p.estado != EstadoPrestamo.reservado) {
      throw AppException.transicion;
    }
    prestamos[p.id] = p.copyWith(estado: EstadoPrestamo.caducado);
    notificar();
  }

  Future<Prestamo> retirarMaterial(String recursoId) async {
    final yo = requerirSesion();
    await latencia();
    final t = ahora();
    final r = recursoOError(recursoId);
    if (_tieneRetrasos(yo.id)) throw AppException.prestamoRetrasado;
    final mio = _prestamoVigente(recursoId, yo.id);
    final estado = estadoMaterial(r, prestamos.values, t);
    final Prestamo nuevo;
    if (mio != null && mio.estado == EstadoPrestamo.reservado) {
      nuevo = mio.copyWith(estado: EstadoPrestamo.activo, inicio: t, plazo: t.add(ajustes.plazoPrestamo));
    } else if (estado == EstadoMaterial.disponible) {
      nuevo = Prestamo(
        id: nuevoId('pr'),
        recursoId: recursoId,
        usuarioId: yo.id,
        estado: EstadoPrestamo.activo,
        creado: t,
        inicio: t,
        plazo: t.add(ajustes.plazoPrestamo),
      );
    } else {
      throw AppException.noDisponible;
    }
    prestamos[nuevo.id] = nuevo;
    registrarEvento('material_retirado', recursoId: recursoId);
    notificar();
    return nuevo;
  }

  Future<void> devolverMaterial(String recursoId) async {
    final yo = requerirSesion();
    await latencia();
    final t = ahora();
    final r = recursoOError(recursoId);
    final p = _prestamoVigente(recursoId, yo.id);
    if (p == null || p.estado != EstadoPrestamo.activo) throw AppException.transicion;
    prestamos[p.id] = p.copyWith(
      estado: EstadoPrestamo.pendienteRevision,
      devolucion: t,
      conRetraso: p.plazo != null && t.isAfter(p.plazo!),
    );
    avisarPersonal('Devolución pendiente', '${r.nombre} (${r.codigo}) espera revisión en el mostrador.');
    registrarEvento('material_devuelto', recursoId: recursoId);
    notificar();
  }

  Stream<List<PrestamoVista>> watchDevolucionesPendientes() => vigilar(() {
        final lista = <PrestamoVista>[];
        for (final p in prestamos.values) {
          final r = recursos[p.recursoId];
          if (p.estado == EstadoPrestamo.pendienteRevision && r != null) {
            lista.add(PrestamoVista(prestamo: p, recurso: r, usuario: perfiles[p.usuarioId]));
          }
        }
        return lista;
      });

  Future<void> confirmarRevision(String prestamoId, {bool conDanos = false, String descripcion = ''}) async {
    requerirPersonal();
    await latencia();
    final p = prestamos[prestamoId];
    if (p == null || p.estado != EstadoPrestamo.pendienteRevision) throw AppException.transicion;
    final r = recursoOError(p.recursoId);
    final resultado = evaluarDevolucion(
      devolucion: p.devolucion ?? ahora(),
      plazo: p.plazo ?? ahora(),
      conDanos: conDanos,
    );
    prestamos[p.id] = p.copyWith(estado: EstadoPrestamo.cerrado, conDanos: conDanos);
    if (resultado.estadoFinal == EstadoMaterial.mantenimiento) {
      _crearIncidenciaMaterial(r, descripcion.isEmpty ? 'Daños detectados en la devolución.' : descripcion);
    }
    if (resultado.sumaStrike) {
      sumarStrike(p.usuarioId, MotivoStrike.retraso, r.codigo);
      avisar(p.usuarioId, 'Devolución con retraso', 'Has devuelto ${r.nombre} fuera de plazo. Se ha sumado un strike.');
    } else {
      avisar(p.usuarioId, 'Devolución confirmada', 'El personal ha revisado ${r.nombre}. ¡Gracias!');
    }
    notificar();
  }

  void _crearIncidenciaMaterial(Recurso r, String descripcion, {String? fotoPath}) {
    final i = Incidencia(
      id: nuevoId('in'),
      recursoId: r.id,
      tipo: TipoIncidencia.material,
      apertura: ahora(),
      descripcion: descripcion,
      fotoPath: fotoPath,
      utilizable: false,
      reportantes: {usuarioActualId ?? ''},
    );
    incidencias[i.id] = i;
    recursos[r.id] = r.copyWith(enMantenimiento: true);
    registrarEvento('incidencia_material', recursoId: r.id);
  }

  String nuevoTokenEtiqueta() => _tokenAleatorio('t');

  bool _tokenEnUso(String token) =>
      recursos.values.any((r) => r.token == token) || objetos.values.any((o) => o.token == token);

  Future<void> altaMaterial(
      {required String nombre, required String categoria, required String codigo, required String token}) async {
    requerirPersonal();
    await latencia();
    if (_tokenEnUso(token)) throw AppException.etiquetaEnUso;
    final cod = codigo.trim().toUpperCase();
    if (cod.isEmpty || recursos.values.any((r) => r.codigo == cod)) {
      throw const AppException('CODIGO', 'El código está vacío o ya existe.');
    }
    final id = nuevoId('m_');
    recursos[id] = Recurso(
      id: id,
      tipo: TipoRecurso.material,
      codigo: cod,
      nombre: nombre.trim(),
      token: token,
      categoria: categoria,
      planta: 'Mostrador planta baja',
    );
    registrarEvento('material_alta', recursoId: id);
    notificar();
  }

  Future<void> modificarMaterial(String recursoId, {required String nombre, required String categoria}) async {
    requerirPersonal();
    await latencia();
    final r = recursoOError(recursoId);
    recursos[r.id] = r.copyWith(nombre: nombre.trim(), categoria: categoria);
    notificar();
  }

  Future<void> bajaMaterial(String recursoId) async {
    requerirPersonal();
    await latencia();
    final r = recursoOError(recursoId);
    final enUso = prestamos.values.any((p) =>
        p.recursoId == r.id &&
        (p.estado == EstadoPrestamo.activo || p.estado == EstadoPrestamo.pendienteRevision));
    if (enUso) throw const AppException('EN_PRESTAMO', 'No se puede dar de baja: está prestado.');
    recursos[r.id] = r.copyWith(activo: false);
    registrarEvento('material_baja', recursoId: r.id);
    notificar();
  }

  Future<void> registrarIncidenciaMaterial(String recursoId, String descripcion, {String? fotoPath}) async {
    requerirPersonal();
    await latencia();
    final r = recursoOError(recursoId);
    _crearIncidenciaMaterial(r, descripcion.trim().isEmpty ? 'Avería sin describir.' : descripcion.trim(),
        fotoPath: fotoPath);
    notificar();
  }
}
