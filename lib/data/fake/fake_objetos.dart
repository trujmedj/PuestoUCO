part of 'fake_backend.dart';

/// CU-25 a CU-28: mis objetos y objetos perdidos.
mixin _ObjetosFake on _FakeBase {
  Stream<List<ObjetoPersonal>> watchMisObjetos() => vigilar(() {
        final uid = usuarioActualId;
        return objetos.values.where((o) => o.duenoId == uid).toList();
      });

  String nuevoTokenObjeto() => _tokenAleatorio('o');

  Future<void> registrarObjeto(
      {required String nombre, required String categoria, String? token, String descripcion = ''}) async {
    final yo = requerirSesion();
    await latencia();
    final t = token?.trim() ?? '';
    if (t.isNotEmpty) {
      final enUso = recursos.values.any((r) => r.token == t) || objetos.values.any((o) => o.token == t);
      if (enUso) throw AppException.etiquetaEnUso;
    }
    if (nombre.trim().isEmpty) throw const AppException('NOMBRE', 'Indica un nombre para el objeto.');
    final id = nuevoId('o_');
    objetos[id] = ObjetoPersonal(
      id: id,
      duenoId: yo.id,
      nombre: nombre.trim(),
      categoria: categoria,
      token: t,
      descripcion: descripcion.trim(),
    );
    registrarEvento('objeto_registrado');
    notificar();
  }

  Future<void> modificarObjeto(
      String objetoId, {required String nombre, required String categoria, String descripcion = ''}) async {
    final yo = requerirSesion();
    await latencia();
    if (nombre.trim().isEmpty) throw const AppException('NOMBRE', 'Indica un nombre para el objeto.');
    final o = objetos[objetoId];
    if (o == null || o.duenoId != yo.id) throw AppException.noEsTuya;
    if (o.perdido) {
      throw const AppException(
          'OBJETO_PERDIDO', 'No puedes modificar ni eliminar un objeto marcado como perdido. Márcalo primero como recuperado.');
    }
    objetos[o.id] = o.copyWith(
      nombre: nombre.trim(),
      categoria: categoria.trim().isEmpty ? 'otro' : categoria,
      descripcion: descripcion.trim(),
    );
    registrarEvento('objeto_modificado');
    notificar();
  }

  Future<void> vincularEtiquetaObjeto(String objetoId, String? token) async {
    final yo = requerirSesion();
    await latencia();
    final o = objetos[objetoId];
    if (o == null || o.duenoId != yo.id) throw AppException.noEsTuya;
    if (o.perdido) {
      throw const AppException(
          'OBJETO_PERDIDO', 'No puedes modificar ni eliminar un objeto marcado como perdido. Márcalo primero como recuperado.');
    }
    final t = token?.trim() ?? '';
    if (t.isNotEmpty) {
      final enUso = recursos.values.any((r) => r.token == t) ||
          objetos.values.any((otro) => otro.id != o.id && otro.token == t);
      if (enUso) throw AppException.etiquetaEnUso;
    }
    objetos[o.id] = o.copyWith(token: t);
    registrarEvento(t.isEmpty ? 'objeto_etiqueta_eliminada' : 'objeto_etiqueta_vinculada');
    notificar();
  }

  Future<void> eliminarObjeto(String objetoId) async {
    final yo = requerirSesion();
    await latencia();
    final o = objetos[objetoId];
    if (o == null || o.duenoId != yo.id) throw AppException.noEsTuya;
    if (o.perdido) {
      throw const AppException(
          'OBJETO_PERDIDO', 'No puedes modificar ni eliminar un objeto marcado como perdido. Márcalo primero como recuperado.');
    }
    objetos.remove(o.id);
    registrarEvento('objeto_eliminado');
    notificar();
  }

  Future<void> marcarPerdido(String objetoId, bool perdido) async {
    final yo = requerirSesion();
    await latencia();
    final o = objetos[objetoId];
    if (o == null || o.duenoId != yo.id) throw AppException.noEsTuya;
    objetos[o.id] = o.copyWith(perdido: perdido);
    if (perdido) {
      // Cruce con los objetos encontrados publicados por la biblioteca.
      for (final e in encontrados.values) {
        if (!e.entregado && e.categoria == o.categoria) {
          avisar(yo.id, 'Posible coincidencia',
              'La biblioteca tiene "${e.descripcion}" encontrado en ${e.lugar}. Pásate por el mostrador.',
              importante: true);
        }
      }
    }
    registrarEvento(perdido ? 'objeto_perdido' : 'objeto_recuperado');
    notificar();
  }

  Future<FichaPublica?> fichaPublica(String token) async {
    await latencia();
    for (final o in objetos.values) {
      if (o.token == token) {
        return FichaPublica(
          nombre: o.nombre,
          categoria: o.categoria,
          perdido: o.perdido,
          descripcion: o.perdido ? o.descripcion : '',
        );
      }
    }
    return null;
  }

  Future<void> avisarDueno(String token, String mensaje) async {
    await latencia();
    ObjetoPersonal? objeto;
    for (final o in objetos.values) {
      if (o.token == token) objeto = o;
    }
    if (objeto == null) throw AppException.etiquetaDesconocida;
    final esPersonal = usuarioActual?.esPersonal ?? false;
    if (!objeto.perdido && !esPersonal) throw AppException.noPerdido;
    final texto = mensaje.trim().isEmpty ? 'Alguien lo ha encontrado.' : mensaje.trim();
    final quien = esPersonal ? 'La biblioteca' : 'Alguien';
    avisar(objeto.duenoId, '$quien ha encontrado tu ${objeto.nombre.toLowerCase()}', texto, importante: true);
    registrarEvento('aviso_dueno', usuarioId: objeto.duenoId);
    notificar();
  }

  Stream<List<ObjetoEncontrado>> watchEncontrados() => vigilar(() {
        final lista = encontrados.values.where((e) => !e.entregado).toList()
          ..sort((a, b) => b.fecha.compareTo(a.fecha));
        return lista;
      });

  Future<void> publicarEncontrado(
      {required String categoria, required String descripcion, required String lugar}) async {
    requerirPersonal();
    await latencia();
    final e = ObjetoEncontrado(
      id: nuevoId('en'),
      categoria: categoria,
      descripcion: descripcion.trim(),
      lugar: lugar.trim(),
      fecha: ahora(),
    );
    encontrados[e.id] = e;
    for (final o in objetos.values) {
      if (o.perdido && o.categoria == categoria) {
        avisar(o.duenoId, 'Posible coincidencia',
            'La biblioteca ha encontrado "${e.descripcion}" en ${e.lugar}. ¿Es tu ${o.nombre.toLowerCase()}?',
            importante: true);
      }
    }
    registrarEvento('encontrado_publicado');
    notificar();
  }

  Future<void> marcarEntregado(String encontradoId) async {
    requerirPersonal();
    await latencia();
    final e = encontrados[encontradoId];
    if (e == null) return;
    encontrados[e.id] = e.copyWith(entregado: true);
    notificar();
  }
}
