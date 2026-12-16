import '../../core/ajustes.dart';
import '../../domain/modelos.dart';

// Conversión de filas de PostgreSQL (JSON de PostgREST) a modelos del dominio.
// Los nombres de los enumerados coinciden con los valores de las columnas.

DateTime? fecha(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

DateTime fechaObligatoria(Object? v) => fecha(v) ?? DateTime.now();

int entero(Object? v, [int porDefecto = 0]) => (v as num?)?.toInt() ?? porDefecto;

String texto(Object? v) => (v as String?) ?? '';

Set<Caracteristica> caracteristicasDe(Object? v) {
  final lista = (v as List?) ?? const [];
  return {
    for (final c in lista)
      for (final e in Caracteristica.values)
        if (e.name == c) e,
  };
}

Perfil perfilDe(Map<String, dynamic> m) => Perfil(
      id: m['id'] as String,
      nombre: texto(m['nombre']),
      email: texto(m['email']),
      rol: Rol.values.byName(texto(m['rol']).isEmpty ? 'estudiante' : m['rol'] as String),
      bloqueadoHasta: fecha(m['bloqueado_hasta']),
      rankingVisible: m['ranking_visible'] == true,
    );

/// "08:30:00" -> 510
int minutosDeHora(Object? v, int porDefecto) {
  final partes = ((v as String?) ?? '').split(':');
  if (partes.length < 2) return porDefecto;
  final h = int.tryParse(partes[0]);
  final m = int.tryParse(partes[1]);
  if (h == null || m == null) return porDefecto;
  return h * 60 + m;
}

Ajustes ajustesDe(Map<String, dynamic> m) {
  Duration s(String c, int porDefecto) => Duration(seconds: entero(m[c], porDefecto));
  return Ajustes(
    ventanaCheckIn: s('ventana_checkin_s', 900),
    duracionPausa: s('duracion_pausa_s', 1800),
    maxDuracionReserva: s('max_duracion_s', 14400),
    ventanaQuorum: s('ventana_quorum_s', 900),
    reservaMaterial: s('reserva_material_s', 1800),
    plazoPrestamo: s('plazo_prestamo_s', 14400),
    avisoAntes: s('aviso_antes_s', 300),
    validezAlerta: s('validez_alerta_s', 7200),
    pomodoroEstudio: s('pomodoro_estudio_s', 1500),
    pomodoroDescanso: s('pomodoro_descanso_s', 300),
    bloqueoPenalizacion: s('bloqueo_s', 172800),
    ventanaNoShows: s('ventana_noshows_s', 1209600),
    maxPausasDia: entero(m['max_pausas_dia'], 2),
    noShowsParaBloqueo: entero(m['no_shows_bloqueo'], 3),
    quorumSala: entero(m['quorum_sala'], 2),
    modoDemo: m['modo_demo'] == true,
    enRedUniversidad: m['simular_fuera_red'] != true,
    aperturaMin: minutosDeHora(m['hora_apertura'], 8 * 60 + 30),
    cierreMin: minutosDeHora(m['hora_cierre'], 21 * 60 + 30),
  );
}

Recurso recursoDe(Map<String, dynamic> m) {
  final bi = fecha(m['bloqueo_inicio']);
  final bf = fecha(m['bloqueo_fin']);
  return Recurso(
    id: m['id'] as String,
    tipo: TipoRecurso.values.byName(m['tipo'] as String),
    codigo: texto(m['codigo']),
    nombre: texto(m['nombre']),
    token: '', // los tokens no se exponen a los clientes
    zona: texto(m['zona']),
    planta: texto(m['planta']),
    fila: entero(m['fila']),
    columna: entero(m['columna']),
    caracteristicas: caracteristicasDe(m['caracteristicas']),
    capacidad: entero(m['capacidad'], 1),
    categoria: texto(m['categoria']),
    activo: m['activo'] != false,
    bloqueo: bi != null && bf != null ? Periodo(bi, bf) : null,
    motivoBloqueo: m['motivo_bloqueo'] as String?,
    enMantenimiento: m['en_mantenimiento'] == true,
  );
}

Reserva reservaDe(Map<String, dynamic> m) {
  final rec = m['recurso'];
  final nombreRecurso = rec is Map ? texto(rec['nombre']) : '';
  return Reserva(
    id: m['id'] as String,
    usuarioId: texto(m['usuario_id']),
    recursoId: m['recurso_id'] as String,
    tipo: TipoRecurso.values.byName(m['tipo'] as String),
    periodo: Periodo(fechaObligatoria(m['inicio']), fechaObligatoria(m['fin'])),
    estado: EstadoReserva.values.byName(m['estado'] as String),
    creada: fechaObligatoria(m['creada']),
    checkIn: fecha(m['check_in']),
    pausasUsadas: entero(m['pausas_usadas']),
    pausaHasta: fecha(m['pausa_hasta']),
    pausaPomodoro: m['pausa_pomodoro'] == true,
    motivo: m['motivo'] == null ? null : MotivoLiberacion.values.byName(m['motivo'] as String),
    quorum: entero(m['quorum']),
    finReal: fecha(m['fin_real']),
    recursoNombre: nombreRecurso.isEmpty ? null : nombreRecurso,
  );
}

MiembroGrupo miembroDe(Map<String, dynamic> m) => MiembroGrupo(
      reservaId: m['reserva_id'] as String,
      usuarioId: m['usuario_id'] as String,
      nombre: texto(m['nombre']),
      email: texto(m['email']),
      estado: EstadoMiembro.values.byName(m['estado'] as String),
      organizador: m['organizador'] == true,
      llegada: fecha(m['llegada']),
    );

Prestamo prestamoDe(Map<String, dynamic> m) => Prestamo(
      id: m['id'] as String,
      recursoId: m['recurso_id'] as String,
      usuarioId: texto(m['usuario_id']),
      estado: EstadoPrestamo.values.byName(m['estado'] as String),
      creado: fechaObligatoria(m['creado']),
      recogerAntes: fecha(m['recoger_antes']),
      inicio: fecha(m['inicio']),
      plazo: fecha(m['plazo']),
      devolucion: fecha(m['devolucion']),
      conRetraso: m['con_retraso'] == true,
      conDanos: m['con_danos'] == true,
    );

Incidencia incidenciaDe(Map<String, dynamic> m) => Incidencia(
      id: m['id'] as String,
      recursoId: m['recurso_id'] as String,
      tipo: TipoIncidencia.values.byName(m['tipo'] as String),
      apertura: fechaObligatoria(m['apertura']),
      descripcion: texto(m['descripcion']),
      fotoPath: m['foto_path'] as String?,
      utilizable: m['utilizable'] != false,
      confirmaciones: entero(m['confirmaciones'], 1),
      estado: EstadoIncidencia.values.byName(m['estado'] as String),
      cierre: fecha(m['cierre']),
    );

Strike strikeDe(Map<String, dynamic> m) => Strike(
      usuarioId: m['usuario_id'] as String,
      fecha: fechaObligatoria(m['fecha']),
      motivo: MotivoStrike.values.byName(m['motivo'] as String),
      recursoCodigo: texto(m['recurso_codigo']),
    );

ObjetoPersonal objetoDe(Map<String, dynamic> m) {
  // etiquetas(token) llega como objeto (relación uno a uno) o como lista.
  final et = m['etiquetas'];
  String token = '';
  if (et is Map) token = texto(et['token']);
  if (et is List && et.isNotEmpty) token = texto((et.first as Map)['token']);
  return ObjetoPersonal(
    id: m['id'] as String,
    duenoId: m['dueno_id'] as String,
    nombre: texto(m['nombre']),
    categoria: texto(m['categoria']),
    token: token,
    descripcion: texto(m['descripcion']),
    perdido: m['perdido'] == true,
  );
}

ObjetoEncontrado encontradoDe(Map<String, dynamic> m) => ObjetoEncontrado(
      id: m['id'] as String,
      categoria: texto(m['categoria']),
      descripcion: texto(m['descripcion']),
      lugar: texto(m['lugar']),
      fecha: fechaObligatoria(m['fecha']),
      entregado: m['entregado'] == true,
    );

SesionEstudio sesionDe(Map<String, dynamic> m) => SesionEstudio(
      usuarioId: m['usuario_id'] as String,
      inicio: fechaObligatoria(m['inicio']),
      minutos: entero(m['minutos']),
      pomodoro: m['pomodoro'] == true,
    );

AlertaHueco alertaDe(Map<String, dynamic> m) => AlertaHueco(
      id: m['id'] as String,
      usuarioId: m['usuario_id'] as String,
      zona: texto(m['zona']),
      filtros: caracteristicasDe(m['filtros']),
      creada: fechaObligatoria(m['creada']),
      hasta: fechaObligatoria(m['hasta']),
      activa: m['activa'] == true,
    );

Aviso avisoDe(Map<String, dynamic> m) => Aviso(
      id: m['id'] as String,
      usuarioId: m['usuario_id'] as String,
      titulo: texto(m['titulo']),
      cuerpo: texto(m['cuerpo']),
      fecha: fechaObligatoria(m['fecha']),
      leido: m['leido'] == true,
      importante: m['importante'] == true,
    );

FichaPublica fichaDe(Map<String, dynamic> m) => FichaPublica(
      nombre: texto(m['nombre']),
      categoria: texto(m['categoria']),
      perdido: m['perdido'] == true,
      descripcion: texto(m['descripcion']),
    );

Periodo periodoDe(Map<String, dynamic> m) => Periodo(fechaObligatoria(m['inicio']), fechaObligatoria(m['fin']));
