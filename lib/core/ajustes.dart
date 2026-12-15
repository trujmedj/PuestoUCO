/// Parámetros configurables (tabla `ajustes`, apartado 1.3).
/// En modo demo los tiempos se reducen a 1-2 minutos.
class Ajustes {
  const Ajustes({
    required this.ventanaCheckIn,
    required this.duracionPausa,
    required this.maxDuracionReserva,
    required this.ventanaQuorum,
    required this.reservaMaterial,
    required this.plazoPrestamo,
    required this.avisoAntes,
    required this.validezAlerta,
    required this.pomodoroEstudio,
    required this.pomodoroDescanso,
    required this.bloqueoPenalizacion,
    required this.ventanaNoShows,
    required this.maxPausasDia,
    required this.noShowsParaBloqueo,
    required this.quorumSala,
    required this.modoDemo,
    required this.enRedUniversidad,
    this.aperturaMin = 8 * 60 + 30,
    this.cierreMin = 21 * 60 + 30,
  });

  factory Ajustes.normales({bool enRedUniversidad = true}) => Ajustes(
        ventanaCheckIn: const Duration(minutes: 15),
        duracionPausa: const Duration(minutes: 30),
        maxDuracionReserva: const Duration(hours: 4),
        ventanaQuorum: const Duration(minutes: 15),
        reservaMaterial: const Duration(minutes: 30),
        plazoPrestamo: const Duration(hours: 4),
        avisoAntes: const Duration(minutes: 5),
        validezAlerta: const Duration(hours: 2),
        pomodoroEstudio: const Duration(minutes: 25),
        pomodoroDescanso: const Duration(minutes: 5),
        bloqueoPenalizacion: const Duration(hours: 48),
        ventanaNoShows: const Duration(days: 14),
        maxPausasDia: 2,
        noShowsParaBloqueo: 3,
        quorumSala: 2,
        modoDemo: false,
        enRedUniversidad: enRedUniversidad,
      );

  factory Ajustes.demo({bool enRedUniversidad = true}) => Ajustes(
        ventanaCheckIn: const Duration(minutes: 1),
        duracionPausa: const Duration(minutes: 2),
        maxDuracionReserva: const Duration(hours: 4),
        ventanaQuorum: const Duration(minutes: 2),
        reservaMaterial: const Duration(minutes: 2),
        plazoPrestamo: const Duration(minutes: 3),
        avisoAntes: const Duration(seconds: 30),
        validezAlerta: const Duration(hours: 2),
        pomodoroEstudio: const Duration(minutes: 2),
        pomodoroDescanso: const Duration(minutes: 1),
        bloqueoPenalizacion: const Duration(hours: 48),
        ventanaNoShows: const Duration(days: 14),
        maxPausasDia: 2,
        noShowsParaBloqueo: 3,
        quorumSala: 2,
        modoDemo: true,
        enRedUniversidad: enRedUniversidad,
      );

  final Duration ventanaCheckIn;
  final Duration duracionPausa;
  final Duration maxDuracionReserva;
  final Duration ventanaQuorum;
  final Duration reservaMaterial;
  final Duration plazoPrestamo;
  final Duration avisoAntes;
  final Duration validezAlerta;
  final Duration pomodoroEstudio;
  final Duration pomodoroDescanso;
  final Duration bloqueoPenalizacion;
  final Duration ventanaNoShows;
  final int maxPausasDia;
  final int noShowsParaBloqueo;
  final int quorumSala;
  final bool modoDemo;

  /// Simula si la petición sale de la red de la universidad (antifraude nivel 2).
  final bool enRedUniversidad;

  /// Horario de la biblioteca en minutos desde medianoche. Lo configura el
  /// personal; las reservas y ampliaciones no pueden pasar del cierre.
  final int aperturaMin;
  final int cierreMin;

  DateTime apertura(DateTime dia) => DateTime(dia.year, dia.month, dia.day).add(Duration(minutes: aperturaMin));

  DateTime cierre(DateTime dia) => DateTime(dia.year, dia.month, dia.day).add(Duration(minutes: cierreMin));

  Ajustes conRed(bool valor) =>
      (modoDemo ? Ajustes.demo(enRedUniversidad: valor) : Ajustes.normales(enRedUniversidad: valor))
          .conHorario(aperturaMin, cierreMin);

  Ajustes conHorario(int apertura, int cierre) => Ajustes(
        ventanaCheckIn: ventanaCheckIn,
        duracionPausa: duracionPausa,
        maxDuracionReserva: maxDuracionReserva,
        ventanaQuorum: ventanaQuorum,
        reservaMaterial: reservaMaterial,
        plazoPrestamo: plazoPrestamo,
        avisoAntes: avisoAntes,
        validezAlerta: validezAlerta,
        pomodoroEstudio: pomodoroEstudio,
        pomodoroDescanso: pomodoroDescanso,
        bloqueoPenalizacion: bloqueoPenalizacion,
        ventanaNoShows: ventanaNoShows,
        maxPausasDia: maxPausasDia,
        noShowsParaBloqueo: noShowsParaBloqueo,
        quorumSala: quorumSala,
        modoDemo: modoDemo,
        enRedUniversidad: enRedUniversidad,
        aperturaMin: apertura,
        cierreMin: cierre,
      );
}
