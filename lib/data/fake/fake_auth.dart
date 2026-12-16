part of 'fake_backend.dart';

/// CU-01 y CU-02. Con Supabase Auth: signUp, signInWithPassword y una única
/// sesión activa por usuario (RF-02).
mixin _AuthFake on _FakeBase {
  Stream<Perfil?> watchSesion() => vigilar(() => usuarioActual);

  Future<void> iniciarSesion(String email, String contrasena) async {
    await latencia();
    final correo = email.trim().toLowerCase();
    Perfil? perfil;
    for (final p in perfiles.values) {
      if (p.email == correo) perfil = p;
    }
    if (perfil == null || contrasenas[correo] != contrasena) throw AppException.credenciales;
    if (!perfil.verificado) throw AppException.noVerificada;
    // Iniciar sesión cierra cualquier otra sesión activa del usuario.
    usuarioActualId = perfil.id;
    registrarEvento('inicio_sesion');
    notificar();
  }

  Future<void> registrar(String nombre, String email, String contrasena) async {
    await latencia();
    final correo = email.trim().toLowerCase();
    if (!AppConfig.esCorreoInstitucional(correo)) throw AppException.correoNoInstitucional;
    if (perfiles.values.any((p) => p.email == correo)) throw AppException.correoEnUso;
    if (contrasena.length < 8) {
      throw const AppException('CONTRASENA', 'La contraseña debe tener al menos 8 caracteres.');
    }
    final id = nuevoId('u_');
    perfiles[id] = Perfil(
      id: id,
      nombre: nombre.trim(),
      email: correo,
      rol: Rol.estudiante,
      verificado: false,
    );
    contrasenas[correo] = contrasena;
    registrarEvento('registro', usuarioId: id);
    notificar();
  }

  /// En la demo, "reenviar" el correo verifica la cuenta directamente.
  Future<void> reenviarVerificacion(String email) async {
    await latencia();
    final correo = email.trim().toLowerCase();
    for (final p in perfiles.values.toList()) {
      if (p.email == correo) perfiles[p.id] = p.copyWith(verificado: true);
    }
    notificar();
  }

  bool _recuperacionPendiente = false;

  bool get recuperacionPendiente => _recuperacionPendiente;

  Stream<bool> watchRecuperacionPendiente() => vigilar(() => _recuperacionPendiente);

  void limpiarRecuperacionPendiente() {
    _recuperacionPendiente = false;
    notificar();
  }

  Future<void> recuperarContrasena(String email) async {
    await latencia();
    final correo = email.trim().toLowerCase();
    if (!AppConfig.esCorreoInstitucional(correo)) throw AppException.correoNoInstitucional;
    if (!perfiles.values.any((p) => p.email == correo)) {
      throw const AppException('USUARIO_NO_ENCONTRADO', 'No hay ninguna cuenta con ese correo.');
    }
  }

  Future<void> actualizarContrasena(String nuevaContrasena) async {
    final yo = requerirSesion();
    await latencia();
    if (nuevaContrasena.length < 8) {
      throw const AppException('CONTRASENA', 'La contraseña debe tener al menos 8 caracteres.');
    }
    contrasenas[yo.email] = nuevaContrasena;
    _recuperacionPendiente = false;
    notificar();
  }

  Future<List<UsuarioDemo>> usuariosDemo() async {
    final lista = perfiles.values
        .map((p) => UsuarioDemo(nombre: p.nombre, email: p.email, rol: p.rol))
        .toList()
      ..sort((a, b) {
        if (a.esPersonal != b.esPersonal) return a.esPersonal ? -1 : 1;
        return a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
      });
    return lista;
  }

  Future<void> cerrarSesion() async {
    usuarioActualId = null;
    notificar();
  }

  Future<void> setRankingVisible(bool visible) async {
    final yo = requerirSesion();
    perfiles[yo.id] = yo.copyWith(rankingVisible: visible);
    notificar();
  }

  Future<void> eliminarCuenta() async {
    final yo = requerirSesion();
    // Derecho de supresión: se borran los datos personales; los eventos ya
    // están seudonimizados.
    for (final r in reservas.values.toList()) {
      if (r.usuarioId == yo.id && r.estado.activa) cerrarReserva(r, MotivoLiberacion.usuario);
    }
    objetos.removeWhere((_, o) => o.duenoId == yo.id);
    alertas.removeWhere((_, a) => a.usuarioId == yo.id);
    avisos.removeWhere((a) => a.usuarioId == yo.id);
    sesiones.removeWhere((s) => s.usuarioId == yo.id);
    contrasenas.remove(yo.email);
    perfiles.remove(yo.id);
    usuarioActualId = null;
    notificar();
  }
}
