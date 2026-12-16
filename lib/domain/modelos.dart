// Modelo de dominio (Anexo II, Figura 107). Cada clase corresponde a una tabla
// de PostgreSQL (apartado 1.4.2). Las clases son inmutables: los cambios se
// hacen con copyWith.

/// Centinela para distinguir "no cambiar" de "poner a null" en copyWith.
const Object _sin = Object();

enum Rol { estudiante, personal }

enum TipoRecurso { puesto, sala, material }

enum EstadoRecurso { libre, reservado, ocupado, pausado, bloqueado }

enum EstadoMaterial { disponible, reservado, prestado, retrasado, mantenimiento }

enum EstadoReserva {
  reservado,
  ocupado,
  pausado,
  finalizada,
  liberada,
  cancelada;

  bool get activa =>
      this == EstadoReserva.reservado ||
      this == EstadoReserva.ocupado ||
      this == EstadoReserva.pausado;
}

enum MotivoLiberacion { usuario, noShow, pausaVencida, finTiempo, bloqueo, sinQuorum }

enum Caracteristica { enchufe, silencio, accesible }

enum TipoIncidencia { enchufe, silla, mesa, luz, limpieza, otro, material }

enum EstadoIncidencia { abierta, resuelta }

enum EstadoMiembro { pendiente, aceptado, llegado }

enum EstadoPrestamo { reservado, activo, pendienteRevision, cerrado, caducado }

enum MotivoStrike { noShow, retraso }

/// Rango de tiempo [inicio, fin). Equivale al tipo tstzrange de PostgreSQL.
class Periodo {
  const Periodo(this.inicio, this.fin);

  final DateTime inicio;
  final DateTime fin;

  /// Mismo criterio que el operador && de rangos.
  bool solapa(Periodo otro) => inicio.isBefore(otro.fin) && otro.inicio.isBefore(fin);

  bool contiene(DateTime t) => !t.isBefore(inicio) && t.isBefore(fin);

  Duration get duracion => fin.difference(inicio);

  @override
  bool operator ==(Object other) =>
      other is Periodo && other.inicio == inicio && other.fin == fin;

  @override
  int get hashCode => Object.hash(inicio, fin);
}

class Perfil {
  const Perfil({
    required this.id,
    required this.nombre,
    required this.email,
    required this.rol,
    this.verificado = true,
    this.bloqueadoHasta,
    this.rankingVisible = false,
  });

  final String id;
  final String nombre;
  final String email;
  final Rol rol;
  final bool verificado;
  final DateTime? bloqueadoHasta;
  final bool rankingVisible;

  bool get esPersonal => rol == Rol.personal;

  bool penalizado(DateTime ahora) =>
      bloqueadoHasta != null && ahora.isBefore(bloqueadoHasta!);

  String get nombrePila => nombre.split(' ').first;

  /// "Antonio M." como en el mockup de la sala.
  String get nombreCorto {
    final partes = nombre.split(' ');
    if (partes.length < 2) return nombre;
    return '${partes[0]} ${partes[1][0]}.';
  }

  String get iniciales {
    final partes = nombre.split(' ').where((p) => p.isNotEmpty).toList();
    if (partes.isEmpty) return '?';
    if (partes.length == 1) return partes[0][0].toUpperCase();
    return (partes[0][0] + partes[1][0]).toUpperCase();
  }

  Perfil copyWith({
    bool? verificado,
    Object? bloqueadoHasta = _sin,
    bool? rankingVisible,
  }) =>
      Perfil(
        id: id,
        nombre: nombre,
        email: email,
        rol: rol,
        verificado: verificado ?? this.verificado,
        bloqueadoHasta: identical(bloqueadoHasta, _sin)
            ? this.bloqueadoHasta
            : bloqueadoHasta as DateTime?,
        rankingVisible: rankingVisible ?? this.rankingVisible,
      );
}

class Recurso {
  const Recurso({
    required this.id,
    required this.tipo,
    required this.codigo,
    required this.nombre,
    required this.token,
    this.zona = '',
    this.planta = '',
    this.fila = 0,
    this.columna = 0,
    this.caracteristicas = const {},
    this.capacidad = 1,
    this.categoria = '',
    this.activo = true,
    this.bloqueo,
    this.motivoBloqueo,
    this.enMantenimiento = false,
  });

  final String id;
  final TipoRecurso tipo;
  final String codigo;
  final String nombre;

  /// Token aleatorio grabado en la etiqueta. Se puede cambiar sin tocar el resto.
  final String token;
  final String zona;
  final String planta;
  final int fila;
  final int columna;
  final Set<Caracteristica> caracteristicas;
  final int capacidad;
  final String categoria;
  final bool activo;
  final Periodo? bloqueo;
  final String? motivoBloqueo;
  final bool enMantenimiento;

  String get ubicacion {
    final partes = <String>[
      if (zona.isNotEmpty) 'Zona $zona',
      if (planta.isNotEmpty) planta,
    ];
    return partes.join(' · ');
  }

  Recurso copyWith({
    String? nombre,
    String? categoria,
    String? token,
    bool? activo,
    Object? bloqueo = _sin,
    Object? motivoBloqueo = _sin,
    bool? enMantenimiento,
  }) =>
      Recurso(
        id: id,
        tipo: tipo,
        codigo: codigo,
        nombre: nombre ?? this.nombre,
        token: token ?? this.token,
        zona: zona,
        planta: planta,
        fila: fila,
        columna: columna,
        caracteristicas: caracteristicas,
        capacidad: capacidad,
        categoria: categoria ?? this.categoria,
        activo: activo ?? this.activo,
        bloqueo: identical(bloqueo, _sin) ? this.bloqueo : bloqueo as Periodo?,
        motivoBloqueo: identical(motivoBloqueo, _sin)
            ? this.motivoBloqueo
            : motivoBloqueo as String?,
        enMantenimiento: enMantenimiento ?? this.enMantenimiento,
      );
}

class Reserva {
  const Reserva({
    required this.id,
    required this.usuarioId,
    required this.recursoId,
    required this.tipo,
    required this.periodo,
    required this.estado,
    required this.creada,
    this.checkIn,
    this.pausasUsadas = 0,
    this.pausaHasta,
    this.pausaPomodoro = false,
    this.motivo,
    this.quorum = 0,
    this.finReal,
    this.recursoNombre,
  });

  final String id;
  final String usuarioId;
  final String recursoId;
  final TipoRecurso tipo;
  final Periodo periodo;
  final EstadoReserva estado;
  final DateTime creada;
  final DateTime? checkIn;
  final int pausasUsadas;
  final DateTime? pausaHasta;

  /// La pausa la ha puesto el descanso del pomodoro y no cuenta como pausa del día.
  final bool pausaPomodoro;
  final MotivoLiberacion? motivo;
  final int quorum;
  final DateTime? finReal;

  /// Nombre del recurso si vino embebido en la consulta (evita consultas N+1).
  final String? recursoNombre;

  DateTime get inicio => periodo.inicio;
  DateTime get fin => periodo.fin;

  Reserva copyWith({
    Periodo? periodo,
    EstadoReserva? estado,
    Object? checkIn = _sin,
    int? pausasUsadas,
    Object? pausaHasta = _sin,
    bool? pausaPomodoro,
    Object? motivo = _sin,
    Object? finReal = _sin,
    Object? recursoNombre = _sin,
  }) =>
      Reserva(
        id: id,
        usuarioId: usuarioId,
        recursoId: recursoId,
        tipo: tipo,
        periodo: periodo ?? this.periodo,
        estado: estado ?? this.estado,
        creada: creada,
        checkIn: identical(checkIn, _sin) ? this.checkIn : checkIn as DateTime?,
        pausasUsadas: pausasUsadas ?? this.pausasUsadas,
        pausaHasta:
            identical(pausaHasta, _sin) ? this.pausaHasta : pausaHasta as DateTime?,
        pausaPomodoro: pausaPomodoro ?? this.pausaPomodoro,
        motivo: identical(motivo, _sin) ? this.motivo : motivo as MotivoLiberacion?,
        quorum: quorum,
        finReal: identical(finReal, _sin) ? this.finReal : finReal as DateTime?,
        recursoNombre:
            identical(recursoNombre, _sin) ? this.recursoNombre : recursoNombre as String?,
      );
}

class MiembroGrupo {
  const MiembroGrupo({
    required this.reservaId,
    required this.usuarioId,
    required this.nombre,
    required this.email,
    required this.estado,
    this.organizador = false,
    this.llegada,
  });

  final String reservaId;
  final String usuarioId;
  final String nombre;
  final String email;
  final EstadoMiembro estado;
  final bool organizador;
  final DateTime? llegada;

  MiembroGrupo copyWith({EstadoMiembro? estado, DateTime? llegada}) => MiembroGrupo(
        reservaId: reservaId,
        usuarioId: usuarioId,
        nombre: nombre,
        email: email,
        estado: estado ?? this.estado,
        organizador: organizador,
        llegada: llegada ?? this.llegada,
      );
}

class Prestamo {
  const Prestamo({
    required this.id,
    required this.recursoId,
    required this.usuarioId,
    required this.estado,
    required this.creado,
    this.recogerAntes,
    this.inicio,
    this.plazo,
    this.devolucion,
    this.conRetraso = false,
    this.conDanos = false,
  });

  final String id;
  final String recursoId;
  final String usuarioId;
  final EstadoPrestamo estado;
  final DateTime creado;

  /// Solo en estado reservado: hora límite para recogerlo en el mostrador.
  final DateTime? recogerAntes;
  final DateTime? inicio;
  final DateTime? plazo;
  final DateTime? devolucion;
  final bool conRetraso;
  final bool conDanos;

  bool retrasado(DateTime ahora) =>
      estado == EstadoPrestamo.activo && plazo != null && ahora.isAfter(plazo!);

  Prestamo copyWith({
    EstadoPrestamo? estado,
    DateTime? inicio,
    DateTime? plazo,
    DateTime? devolucion,
    bool? conRetraso,
    bool? conDanos,
  }) =>
      Prestamo(
        id: id,
        recursoId: recursoId,
        usuarioId: usuarioId,
        estado: estado ?? this.estado,
        creado: creado,
        recogerAntes: recogerAntes,
        inicio: inicio ?? this.inicio,
        plazo: plazo ?? this.plazo,
        devolucion: devolucion ?? this.devolucion,
        conRetraso: conRetraso ?? this.conRetraso,
        conDanos: conDanos ?? this.conDanos,
      );
}

class Incidencia {
  const Incidencia({
    required this.id,
    required this.recursoId,
    required this.tipo,
    required this.apertura,
    this.descripcion = '',
    this.fotoPath,
    this.utilizable = true,
    this.confirmaciones = 1,
    this.estado = EstadoIncidencia.abierta,
    this.cierre,
    this.reportantes = const {},
  });

  final String id;
  final String recursoId;
  final TipoIncidencia tipo;
  final DateTime apertura;
  final String descripcion;
  final String? fotoPath;
  final bool utilizable;
  final int confirmaciones;
  final EstadoIncidencia estado;
  final DateTime? cierre;
  final Set<String> reportantes;

  Incidencia copyWith({
    int? confirmaciones,
    bool? utilizable,
    EstadoIncidencia? estado,
    DateTime? cierre,
    Set<String>? reportantes,
  }) =>
      Incidencia(
        id: id,
        recursoId: recursoId,
        tipo: tipo,
        apertura: apertura,
        descripcion: descripcion,
        fotoPath: fotoPath,
        utilizable: utilizable ?? this.utilizable,
        confirmaciones: confirmaciones ?? this.confirmaciones,
        estado: estado ?? this.estado,
        cierre: cierre ?? this.cierre,
        reportantes: reportantes ?? this.reportantes,
      );
}

class Strike {
  const Strike({
    required this.usuarioId,
    required this.fecha,
    required this.motivo,
    this.recursoCodigo = '',
  });

  final String usuarioId;
  final DateTime fecha;
  final MotivoStrike motivo;
  final String recursoCodigo;
}

class ObjetoPersonal {
  const ObjetoPersonal({
    required this.id,
    required this.duenoId,
    required this.nombre,
    required this.categoria,
    required this.token,
    this.descripcion = '',
    this.perdido = false,
  });

  final String id;
  final String duenoId;
  final String nombre;

  /// mochila, auriculares, portatil, llaves, botella, estuche, otro
  final String categoria;
  final String token;
  final String descripcion;
  final bool perdido;

  ObjetoPersonal copyWith({
    String? nombre,
    String? categoria,
    String? token,
    String? descripcion,
    bool? perdido,
  }) =>
      ObjetoPersonal(
        id: id,
        duenoId: duenoId,
        nombre: nombre ?? this.nombre,
        categoria: categoria ?? this.categoria,
        token: token ?? this.token,
        descripcion: descripcion ?? this.descripcion,
        perdido: perdido ?? this.perdido,
      );
}

class ObjetoEncontrado {
  const ObjetoEncontrado({
    required this.id,
    required this.categoria,
    required this.descripcion,
    required this.lugar,
    required this.fecha,
    this.entregado = false,
  });

  final String id;
  final String categoria;
  final String descripcion;
  final String lugar;
  final DateTime fecha;
  final bool entregado;

  ObjetoEncontrado copyWith({bool? entregado}) => ObjetoEncontrado(
        id: id,
        categoria: categoria,
        descripcion: descripcion,
        lugar: lugar,
        fecha: fecha,
        entregado: entregado ?? this.entregado,
      );
}

class SesionEstudio {
  const SesionEstudio({
    required this.usuarioId,
    required this.inicio,
    required this.minutos,
    this.pomodoro = false,
  });

  final String usuarioId;
  final DateTime inicio;
  final int minutos;
  final bool pomodoro;
}

class AlertaHueco {
  const AlertaHueco({
    required this.id,
    required this.usuarioId,
    required this.zona,
    required this.filtros,
    required this.creada,
    required this.hasta,
    this.activa = true,
  });

  final String id;
  final String usuarioId;
  final String zona;
  final Set<Caracteristica> filtros;
  final DateTime creada;
  final DateTime hasta;
  final bool activa;

  AlertaHueco desactivada() => AlertaHueco(
        id: id,
        usuarioId: usuarioId,
        zona: zona,
        filtros: filtros,
        creada: creada,
        hasta: hasta,
        activa: false,
      );
}

class Aviso {
  const Aviso({
    required this.id,
    required this.usuarioId,
    required this.titulo,
    required this.cuerpo,
    required this.fecha,
    this.leido = false,
    this.importante = false,
  });

  final String id;
  final String usuarioId;
  final String titulo;
  final String cuerpo;
  final DateTime fecha;
  final bool leido;

  /// Alerta (vence el check-in, la pausa o el préstamo) frente a aviso discreto.
  final bool importante;

  Aviso leidoCopia() => Aviso(
        id: id,
        usuarioId: usuarioId,
        titulo: titulo,
        cuerpo: cuerpo,
        fecha: fecha,
        leido: true,
        importante: importante,
      );
}

/// Evento de auditoría con identificador seudonimizado (base de los KPI).
class Evento {
  const Evento({
    required this.tipo,
    required this.fecha,
    required this.usuarioSeudonimo,
    this.recursoId,
  });

  final String tipo;
  final DateTime fecha;
  final String usuarioSeudonimo;
  final String? recursoId;
}

// ---------------------------------------------------------------------------
// Vistas: lo que devuelven las consultas para pintar las pantallas.
// ---------------------------------------------------------------------------

/// Vista del mapa: solo el estado, nunca quién ocupa el puesto (RNF-08).
class PuestoVista {
  const PuestoVista({
    required this.recurso,
    required this.estado,
    required this.incidenciasAbiertas,
    required this.esMio,
  });

  final Recurso recurso;
  final EstadoRecurso estado;
  final int incidenciasAbiertas;
  final bool esMio;
}

class SalaVista {
  const SalaVista({
    required this.sala,
    required this.estado,
    required this.ocupados,
  });

  final Recurso sala;
  final EstadoRecurso estado;

  /// Periodos reservados en las próximas 48 h.
  final List<Periodo> ocupados;
}

class ReservaSalaVista {
  const ReservaSalaVista({
    required this.reserva,
    required this.sala,
    required this.miembros,
    required this.yo,
  });

  final Reserva reserva;
  final Recurso sala;
  final List<MiembroGrupo> miembros;
  final MiembroGrupo yo;

  bool get soyOrganizador => yo.organizador;
  int get llegadas => miembros.where((m) => m.estado == EstadoMiembro.llegado).length;
  bool get quorumAlcanzado => llegadas >= reserva.quorum;
}

class MaterialVista {
  const MaterialVista({
    required this.recurso,
    required this.estado,
    this.miPrestamo,
  });

  final Recurso recurso;
  final EstadoMaterial estado;
  final Prestamo? miPrestamo;
}

class PrestamoVista {
  const PrestamoVista({required this.prestamo, required this.recurso, this.usuario});

  final Prestamo prestamo;
  final Recurso recurso;

  /// Solo lo ve el personal.
  final Perfil? usuario;
}

class IncidenciaVista {
  const IncidenciaVista({required this.incidencia, required this.recurso});

  final Incidencia incidencia;
  final Recurso recurso;
}

class ResultadoIncidencia {
  const ResultadoIncidencia({required this.nueva, required this.confirmaciones});

  final bool nueva;
  final int confirmaciones;
}

class FichaPublica {
  const FichaPublica({
    required this.nombre,
    required this.categoria,
    required this.perdido,
    this.descripcion = '',
  });

  final String nombre;
  final String categoria;
  final bool perdido;
  final String descripcion;
}

class EstadisticasEstudio {
  const EstadisticasEstudio({
    required this.minutosSemana,
    required this.rachaDias,
    required this.minutosPorDia,
    required this.insignias,
    required this.totalMinutos,
    required this.sesiones,
  });

  final int minutosSemana;
  final int rachaDias;

  /// Minutos de lunes a domingo de la semana actual.
  final List<int> minutosPorDia;
  final List<String> insignias;
  final int totalMinutos;
  final int sesiones;
}

class EntradaRanking {
  const EntradaRanking({required this.nombre, required this.minutos, required this.soyYo});

  final String nombre;
  final int minutos;
  final bool soyYo;
}

class Recomendacion {
  const Recomendacion({
    required this.zona,
    required this.hora,
    required this.probabilidadLibre,
  });

  final String zona;
  final int hora;
  final double probabilidadLibre;
}

class RecomendacionesHora {
  const RecomendacionesHora({required this.mejores, required this.ocupacion});

  final List<Recomendacion> mejores;

  /// zona -> hora -> ocupación media (0..1)
  final Map<String, Map<int, double>> ocupacion;
}

class ResumenOcupacion {
  const ResumenOcupacion({
    required this.ocupacionEfectiva,
    required this.tasaNoShow,
    required this.conversion,
    required this.abandonoPausas,
    required this.ocupacionActualPorZona,
    required this.ocupacionPorFranja,
    required this.incidenciasAbiertas,
    required this.reservasAnalizadas,
  });

  final double ocupacionEfectiva;
  final double tasaNoShow;
  final double conversion;
  final double abandonoPausas;
  final Map<String, double> ocupacionActualPorZona;
  final Map<int, double> ocupacionPorFranja;
  final int incidenciasAbiertas;
  final int reservasAnalizadas;
}

class ResumenInicio {
  const ResumenInicio({
    required this.puestosLibres,
    required this.salasLibres,
    required this.materialDisponible,
    required this.misObjetos,
    required this.objetosPerdidos,
    required this.rachaDias,
    required this.minutosSemana,
    required this.avisosNoLeidos,
    required this.incidenciasAbiertas,
  });

  final int puestosLibres;
  final int salasLibres;
  final int materialDisponible;
  final int misObjetos;
  final int objetosPerdidos;
  final int rachaDias;
  final int minutosSemana;
  final int avisosNoLeidos;
  final int incidenciasAbiertas;
}

class EtiquetaDemo {
  const EtiquetaDemo(this.nombre, this.descripcion, this.contenido);

  final String nombre;
  final String descripcion;

  /// Lo que se leería de la etiqueta (normalmente la URL).
  final String contenido;
}

/// Usuario registrado en la base de datos mostrado en el desplegable de demos.
class UsuarioDemo {
  const UsuarioDemo({required this.nombre, required this.email, required this.rol});

  final String nombre;
  final String email;
  final Rol rol;

  bool get esPersonal => rol == Rol.personal;
}
