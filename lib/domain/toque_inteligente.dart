import '../core/ajustes.dart';
import '../core/formato.dart';
import 'modelos.dart';

/// Lo que el servidor sabe de una etiqueta y del usuario que la toca.
sealed class ContextoEtiqueta {
  const ContextoEtiqueta({required this.token});
  final String token;
}

class ContextoRecurso extends ContextoEtiqueta {
  const ContextoRecurso({
    required super.token,
    required this.recurso,
    required this.estado,
    required this.rol,
    required this.penalizado,
    required this.pausasHoy,
    this.miReservaAqui,
    this.tengoOtraReservaPuesto = false,
    this.miSalaAqui,
    this.estadoMaterial,
    this.miPrestamo,
    this.incidenciasAbiertas = 0,
  });

  final Recurso recurso;
  final EstadoRecurso estado;
  final Rol rol;
  final bool penalizado;
  final int pausasHoy;

  /// Reserva activa del usuario sobre este puesto.
  final Reserva? miReservaAqui;

  /// El usuario tiene una reserva de puesto activa en otro sitio.
  final bool tengoOtraReservaPuesto;

  /// Reserva de sala en curso de la que el usuario es miembro.
  final ReservaSalaVista? miSalaAqui;
  final EstadoMaterial? estadoMaterial;
  final Prestamo? miPrestamo;
  final int incidenciasAbiertas;
}

class ContextoObjeto extends ContextoEtiqueta {
  const ContextoObjeto({
    required super.token,
    required this.ficha,
    required this.esMio,
    required this.rol,
  });

  final FichaPublica ficha;
  final bool esMio;
  final Rol? rol;
}

enum AccionEtiqueta {
  reservarAhora('Sentarme aquí'),
  checkIn('Confirmar llegada (check-in)'),
  pausar('Pausar'),
  reanudar('Reanudar'),
  liberar('Liberar puesto'),
  cancelarReserva('Cancelar reserva'),
  confirmarLlegadaSala('Confirmar mi llegada'),
  retirarMaterial('Retirar material'),
  devolverMaterial('Devolver material'),
  reportarIncidencia('Reportar incidencia'),
  avisarDueno('Avisar al dueño'),
  verMisObjetos('Ver mis objetos');

  const AccionEtiqueta(this.etiqueta);
  final String etiqueta;
}

class DecisionToque {
  const DecisionToque({
    required this.estadoTexto,
    required this.explicacion,
    this.sugerida,
    this.otras = const [],
  });

  /// Texto del chip de estado: «Reservado por ti», «Ocupado»...
  final String estadoTexto;
  final String explicacion;
  final AccionEtiqueta? sugerida;
  final List<AccionEtiqueta> otras;

  List<AccionEtiqueta> get todas => [if (sugerida != null) sugerida!, ...otras];
}

/// Toque inteligente (RF-05, CU-03): decide la acción según el tipo de
/// recurso y el estado del usuario.
DecisionToque decidirToque(ContextoEtiqueta c, DateTime ahora, Ajustes ajustes) {
  return switch (c) {
    ContextoObjeto() => _decidirObjeto(c),
    ContextoRecurso() => switch (c.recurso.tipo) {
        TipoRecurso.puesto => _decidirPuesto(c, ahora, ajustes),
        TipoRecurso.sala => _decidirSala(c, ahora),
        TipoRecurso.material => _decidirMaterial(c),
      },
  };
}

DecisionToque _decidirPuesto(ContextoRecurso c, DateTime ahora, Ajustes ajustes) {
  const reportar = AccionEtiqueta.reportarIncidencia;
  if (c.estado == EstadoRecurso.bloqueado) {
    return DecisionToque(
      estadoTexto: 'Bloqueado',
      explicacion: 'El personal ha bloqueado este puesto'
          '${c.recurso.motivoBloqueo == null ? '' : ' (${c.recurso.motivoBloqueo})'}.',
      otras: const [reportar],
    );
  }
  final mia = c.miReservaAqui;
  if (mia != null) {
    switch (mia.estado) {
      case EstadoReserva.reservado:
        if (ahora.isBefore(mia.inicio)) {
          return DecisionToque(
            estadoTexto: 'Reservado por ti',
            explicacion:
                'Tu reserva empieza a las ${hhmm(mia.inicio)}. Vuelve a tocar la etiqueta entonces.',
            otras: const [AccionEtiqueta.cancelarReserva, reportar],
          );
        }
        return const DecisionToque(
          estadoTexto: 'Reservado por ti',
          explicacion:
              'Como tienes este puesto reservado, la acción sugerida es confirmar tu llegada.',
          sugerida: AccionEtiqueta.checkIn,
          otras: [AccionEtiqueta.cancelarReserva, reportar],
        );
      case EstadoReserva.ocupado:
        final quedan = ajustes.maxPausasDia - c.pausasHoy;
        if (quedan > 0) {
          return DecisionToque(
            estadoTexto: 'Ocupado por ti',
            explicacion:
                'Estás en tu puesto. Puedes pausarlo ${ajustes.duracionPausa.inMinutes} min sin perderlo '
                '(te quedan $quedan pausas hoy) o liberarlo si te vas.',
            sugerida: AccionEtiqueta.pausar,
            otras: const [AccionEtiqueta.liberar, reportar],
          );
        }
        return const DecisionToque(
          estadoTexto: 'Ocupado por ti',
          explicacion: 'Ya has usado las pausas de hoy. Si te vas, libera el puesto.',
          sugerida: AccionEtiqueta.liberar,
          otras: [reportar],
        );
      case EstadoReserva.pausado:
        return const DecisionToque(
          estadoTexto: 'Pausado por ti',
          explicacion: 'Has vuelto de la pausa: toca reanudar para recuperar el puesto.',
          sugerida: AccionEtiqueta.reanudar,
          otras: [AccionEtiqueta.liberar, reportar],
        );
      default:
        break;
    }
  }
  if (c.estado == EstadoRecurso.libre) {
    if (c.rol == Rol.personal) {
      // El personal gestiona los puestos, no los reserva para sí mismo.
      return const DecisionToque(
        estadoTexto: 'Libre',
        explicacion: 'El puesto está libre. Como personal de biblioteca puedes bloquearlo desde Gestión '
            'o reportar una incidencia.',
        otras: [reportar],
      );
    }
    if (c.penalizado) {
      return const DecisionToque(
        estadoTexto: 'Libre',
        explicacion: 'Tienes las reservas bloqueadas por acumular no-shows.',
        otras: [reportar],
      );
    }
    if (c.tengoOtraReservaPuesto) {
      return const DecisionToque(
        estadoTexto: 'Libre',
        explicacion: 'Ya tienes otra reserva de puesto activa. Libérala para reservar este.',
        otras: [reportar],
      );
    }
    return const DecisionToque(
      estadoTexto: 'Libre',
      explicacion: 'El puesto está libre. Siéntate: se reserva desde ahora con el check-in hecho.',
      sugerida: AccionEtiqueta.reservarAhora,
      otras: [reportar],
    );
  }
  // Ocupado por otra persona: nunca se muestra quién (flujo OcupadoPorOtro).
  return DecisionToque(
    estadoTexto: _textoEstado(c.estado),
    explicacion: 'Este puesto está en uso. Mira el mapa para encontrar otro libre.',
    otras: const [reportar],
  );
}

DecisionToque _decidirSala(ContextoRecurso c, DateTime ahora) {
  final s = c.miSalaAqui;
  if (s == null) {
    return DecisionToque(
      estadoTexto: _textoEstado(c.estado),
      explicacion: 'No eres miembro de ninguna reserva en curso de esta sala.',
      otras: const [AccionEtiqueta.reportarIncidencia],
    );
  }
  if (s.yo.estado == EstadoMiembro.llegado) {
    return DecisionToque(
      estadoTexto: 'Tu reserva',
      explicacion:
          'Ya has confirmado tu llegada. Llegadas: ${s.llegadas} de ${s.reserva.quorum} necesarias.',
      otras: const [AccionEtiqueta.reportarIncidencia],
    );
  }
  return DecisionToque(
    estadoTexto: 'Tu reserva',
    explicacion:
        'Eres miembro de la reserva de ${hhmm(s.reserva.inicio)} a ${hhmm(s.reserva.fin)}. Confirma que has llegado.',
    sugerida: AccionEtiqueta.confirmarLlegadaSala,
    otras: const [AccionEtiqueta.reportarIncidencia],
  );
}

DecisionToque _decidirMaterial(ContextoRecurso c) {
  final p = c.miPrestamo;
  if (p != null && p.estado == EstadoPrestamo.activo) {
    return const DecisionToque(
      estadoTexto: 'Prestado a ti',
      explicacion: 'Tienes este material en préstamo. Tócalo en el mostrador para devolverlo.',
      sugerida: AccionEtiqueta.devolverMaterial,
    );
  }
  if (p != null && p.estado == EstadoPrestamo.pendienteRevision) {
    return const DecisionToque(
      estadoTexto: 'Devuelto',
      explicacion: 'Devolución registrada. El personal está revisando el material.',
    );
  }
  final e = c.estadoMaterial ?? EstadoMaterial.disponible;
  final reservadoPorMi = p != null && p.estado == EstadoPrestamo.reservado;
  if (e == EstadoMaterial.disponible || reservadoPorMi) {
    return DecisionToque(
      estadoTexto: reservadoPorMi ? 'Reservado por ti' : 'Disponible',
      explicacion: 'Puedes retirar este material ahora. Se te indicará el plazo de devolución.',
      sugerida: AccionEtiqueta.retirarMaterial,
    );
  }
  return DecisionToque(
    estadoTexto: _textoMaterial(e),
    explicacion: 'Este material no está disponible ahora.',
  );
}

DecisionToque _decidirObjeto(ContextoObjeto c) {
  if (c.esMio) {
    return DecisionToque(
      estadoTexto: c.ficha.perdido ? 'Perdido' : 'Tuyo',
      explicacion: 'Esta pegatina es de tu objeto «${c.ficha.nombre}».',
      sugerida: AccionEtiqueta.verMisObjetos,
    );
  }
  if (c.ficha.perdido || c.rol == Rol.personal) {
    return DecisionToque(
      estadoTexto: c.ficha.perdido ? 'Objeto perdido' : 'Con dueño',
      explicacion: 'Puedes avisar a su dueño sin ver sus datos ni que él vea los tuyos.',
      sugerida: AccionEtiqueta.avisarDueno,
    );
  }
  return const DecisionToque(
    estadoTexto: 'Con dueño',
    explicacion: 'Este objeto tiene dueño y no está marcado como perdido.',
  );
}

String _textoEstado(EstadoRecurso e) => switch (e) {
      EstadoRecurso.libre => 'Libre',
      EstadoRecurso.reservado => 'Reservado',
      EstadoRecurso.ocupado => 'Ocupado',
      EstadoRecurso.pausado => 'Pausado',
      EstadoRecurso.bloqueado => 'Bloqueado',
    };

String _textoMaterial(EstadoMaterial e) => switch (e) {
      EstadoMaterial.disponible => 'Disponible',
      EstadoMaterial.reservado => 'Reservado',
      EstadoMaterial.prestado => 'Prestado',
      EstadoMaterial.retrasado => 'Retrasado',
      EstadoMaterial.mantenimiento => 'Mantenimiento',
    };
