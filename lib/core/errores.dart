/// Error de negocio con un código estable, igual que los que devolverán las
/// funciones RPC de PostgreSQL (YA_RESERVADO, LIMITE_RESERVAS...).
class AppException implements Exception {
  const AppException(this.codigo, this.mensaje);

  final String codigo;
  final String mensaje;

  static const sinSesion =
      AppException('SIN_SESION', 'Tienes que iniciar sesión.');
  static const soloPersonal =
      AppException('SOLO_PERSONAL', 'Solo el personal de biblioteca puede hacer esto.');
  static const yaReservado =
      AppException('YA_RESERVADO', 'Otra persona lo ha reservado antes. Elige otra franja.');
  static const limiteReservas = AppException(
      'LIMITE_RESERVAS', 'Ya tienes una reserva de puesto activa.');
  static const penalizado = AppException('PENALIZADO',
      'Tienes las reservas bloqueadas por acumular no-shows.');
  static const ventanaVencida = AppException('VENTANA_VENCIDA',
      'La ventana de check-in ha vencido y la reserva se ha liberado.');
  static const fueraRed = AppException('FUERA_RED',
      'Tienes que estar conectado a la red de la universidad.');
  static const sinPausas =
      AppException('SIN_PAUSAS', 'Ya has usado las pausas de hoy.');
  static const pausaVencida = AppException(
      'PAUSA_VENCIDA', 'La pausa ha vencido y el puesto se ha liberado.');
  static const noEsTuya =
      AppException('NO_ES_TUYA', 'Esta reserva no es tuya.');
  static const transicion =
      AppException('TRANSICION', 'Esa acción no está permitida ahora.');
  static const etiquetaDesconocida =
      AppException('ETIQUETA_DESCONOCIDA', 'Etiqueta no válida.');
  static const etiquetaEnUso = AppException(
      'ETIQUETA_EN_USO', 'Esa etiqueta ya pertenece a otro recurso.');
  static const aforo =
      AppException('AFORO', 'Se supera la capacidad de la sala.');
  static const noMiembro =
      AppException('NO_MIEMBRO', 'No eres miembro de esta reserva.');
  static const siguienteReservada = AppException(
      'SIGUIENTE_RESERVADA', 'No se puede ampliar: la franja siguiente está reservada.');
  static const prestamoRetrasado = AppException('PRESTAMO_RETRASADO',
      'Tienes un préstamo retrasado. Devuélvelo antes de pedir más material.');
  static const noDisponible =
      AppException('NO_DISPONIBLE', 'El material no está disponible.');
  static const bloqueado =
      AppException('BLOQUEADO', 'El recurso está bloqueado por el personal.');
  static const duracion = AppException(
      'DURACION', 'La duración o la fecha de la reserva no es válida.');
  static const credenciales =
      AppException('CREDENCIALES', 'Correo o contraseña incorrectos.');
  static const noVerificada = AppException(
      'NO_VERIFICADA', 'Verifica tu correo antes de iniciar sesión.');
  static const correoNoInstitucional = AppException(
      'CORREO_NO_INSTITUCIONAL', 'Solo se admite el correo institucional @uco.es.');
  static const correoEnUso =
      AppException('CORREO_EN_USO', 'Ya existe una cuenta con ese correo.');
  static const noPerdido = AppException(
      'NO_PERDIDO', 'Este objeto no está marcado como perdido.');

  static const _conocidos = <AppException>[
    sinSesion, soloPersonal, yaReservado, limiteReservas, penalizado, ventanaVencida, fueraRed,
    sinPausas, pausaVencida, noEsTuya, transicion, etiquetaDesconocida, etiquetaEnUso, aforo,
    noMiembro, siguienteReservada, prestamoRetrasado, noDisponible, bloqueado, duracion,
    credenciales, noVerificada, correoNoInstitucional, correoEnUso, noPerdido,
  ];

  static const _otros = <String, String>{
    'AUN_NO': 'Tu reserva todavía no ha empezado.',
    'NOMBRE': 'Indica un nombre para el objeto.',
    'ALERTA_REPETIDA': 'Ya tienes una alerta activa en esa zona.',
    'DEMASIADOS_AVISOS': 'Ya se ha avisado muchas veces al dueño. Inténtalo más tarde.',
    'USUARIO_NO_ENCONTRADO': 'No hay ninguna cuenta con ese correo.',
    'CODIGO': 'El código está vacío o ya existe.',
    'EN_PRESTAMO': 'No se puede dar de baja: está prestado.',
    'CONTRASENA': 'La contraseña debe tener al menos 8 caracteres.',
    'FUERA_HORARIO': 'La franja está fuera del horario de la biblioteca.',
    'CIERRE': 'No se puede ampliar más allá del cierre de la biblioteca.',
    'HORARIO': 'La hora de apertura tiene que ser anterior a la de cierre.',
    'TOKEN': 'El identificador de la etiqueta no es válido.',
    'OBJETO_PERDIDO': 'No puedes modificar ni eliminar un objeto marcado como perdido. Márcalo primero como recuperado.',
  };

  static const _detallesHttpGenericos = <String>{
    'bad request',
    'unauthorized',
    'forbidden',
    'not found',
    'conflict',
    'unprocessable entity',
    'internal server error',
  };

  /// Traduce el código que devuelve una función RPC (raise exception 'CODIGO').
  /// Si el servidor manda un detalle real (no el texto genérico del estado HTTP
  /// de PostgREST, como «Bad Request»), se usa como mensaje.
  static AppException desdeCodigo(String codigo, [String? detalle]) {
    final c = codigo.trim();
    final limpio = detalle?.trim() ?? '';
    final tieneDetalle = limpio.isNotEmpty && !_detallesHttpGenericos.contains(limpio.toLowerCase());
    for (final e in _conocidos) {
      if (e.codigo == c) return tieneDetalle ? AppException(c, limpio) : e;
    }
    if (tieneDetalle) return AppException(c, limpio);
    final texto = _otros[c];
    if (texto != null) return AppException(c, texto);
    return AppException(c, 'No se ha podido completar la acción ($c).');
  }

  /// Código de PostgREST cuando la función RPC no existe en la base de datos
  /// (normalmente porque falta aplicar una migración en Supabase).
  static const codigoFuncionInexistente = 'PGRST202';

  static const funcionNoDisponible = AppException(
    'FUNCION_NO_DISPONIBLE',
    'Esta acción todavía no está disponible en el servidor: falta aplicar la última '
        'actualización de la base de datos. Avisa al equipo.',
  );

  /// Traduce un error de PostgREST. Si la función no existe se devuelve un
  /// mensaje claro en lugar del texto técnico en inglés del servidor.
  static AppException desdePostgrest({String? codigo, required String mensaje, String? detalle}) {
    if (codigo == codigoFuncionInexistente) return funcionNoDisponible;
    return desdeCodigo(mensaje, detalle);
  }

  @override
  String toString() => mensaje;
}

/// Mensaje legible para cualquier error.
String mensajeDeError(Object error) {
  if (error is AppException) return error.mensaje;
  return 'Algo ha fallado. Inténtalo de nuevo.';
}
