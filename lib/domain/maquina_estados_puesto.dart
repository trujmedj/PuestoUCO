import 'modelos.dart';

/// Eventos del diagrama de estados del puesto (Anexo II, Figura 105).
enum EventoPuesto { reservar, checkIn, pausar, reanudar, liberar, vencer, bloquear, desbloquear }

class TransicionNoPermitida implements Exception {
  const TransicionNoPermitida(this.desde, this.evento, [this.motivo = '']);

  final EstadoRecurso desde;
  final EventoPuesto evento;
  final String motivo;

  @override
  String toString() =>
      'TransicionNoPermitida: ${evento.name} desde ${desde.name}${motivo.isEmpty ? '' : ' ($motivo)'}';
}

/// Máquina de estados del puesto, desarrollada con TDD (apartado 1.5).
/// Es pura: no conoce el reloj ni la base de datos.
class MaquinaEstadosPuesto {
  const MaquinaEstadosPuesto({this.maxPausasDia = 2});

  final int maxPausasDia;

  /// Devuelve el estado siguiente o lanza [TransicionNoPermitida].
  /// [pausasHoy] son las pausas ya usadas en el día; [pomodoro] indica que la
  /// pausa la provoca el descanso del pomodoro y no cuenta (RF-33).
  EstadoRecurso siguiente(
    EstadoRecurso estado,
    EventoPuesto evento, {
    int pausasHoy = 0,
    bool pomodoro = false,
  }) {
    switch ((estado, evento)) {
      case (EstadoRecurso.libre, EventoPuesto.reservar):
        return EstadoRecurso.reservado;
      case (EstadoRecurso.reservado, EventoPuesto.checkIn):
        return EstadoRecurso.ocupado;
      case (EstadoRecurso.reservado, EventoPuesto.liberar):
      case (EstadoRecurso.reservado, EventoPuesto.vencer):
        return EstadoRecurso.libre;
      case (EstadoRecurso.ocupado, EventoPuesto.pausar):
        if (!pomodoro && pausasHoy >= maxPausasDia) {
          throw TransicionNoPermitida(estado, evento, 'sin pausas disponibles hoy');
        }
        return EstadoRecurso.pausado;
      case (EstadoRecurso.ocupado, EventoPuesto.liberar):
      case (EstadoRecurso.ocupado, EventoPuesto.vencer):
        return EstadoRecurso.libre;
      case (EstadoRecurso.pausado, EventoPuesto.reanudar):
        return EstadoRecurso.ocupado;
      case (EstadoRecurso.pausado, EventoPuesto.liberar):
      case (EstadoRecurso.pausado, EventoPuesto.vencer):
        return EstadoRecurso.libre;
      case (EstadoRecurso.bloqueado, EventoPuesto.desbloquear):
        return EstadoRecurso.libre;
      case (_, EventoPuesto.bloquear) when estado != EstadoRecurso.bloqueado:
        return EstadoRecurso.bloqueado;
      default:
        throw TransicionNoPermitida(estado, evento);
    }
  }

  bool permite(EstadoRecurso estado, EventoPuesto evento, {int pausasHoy = 0}) {
    try {
      siguiente(estado, evento, pausasHoy: pausasHoy);
      return true;
    } on TransicionNoPermitida {
      return false;
    }
  }
}

EstadoRecurso estadoDeReserva(EstadoReserva e) => switch (e) {
      EstadoReserva.reservado => EstadoRecurso.reservado,
      EstadoReserva.ocupado => EstadoRecurso.ocupado,
      EstadoReserva.pausado => EstadoRecurso.pausado,
      _ => EstadoRecurso.libre,
    };
