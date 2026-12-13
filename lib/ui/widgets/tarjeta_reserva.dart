import 'package:material_ui/material_ui.dart';

import '../../core/ajustes.dart';
import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import 'comunes.dart';

/// Datos derivados de la cuenta atrás de una reserva activa.
class CuentaAtrasReserva {
  CuentaAtrasReserva._(this.objetivo, this.total, this.leyenda);

  factory CuentaAtrasReserva.de(Reserva r, Ajustes a, DateTime ahora) {
    switch (r.estado) {
      case EstadoReserva.reservado:
        if (ahora.isBefore(r.inicio)) {
          return CuentaAtrasReserva._(r.inicio, r.inicio.difference(r.creada), 'para que empiece tu reserva');
        }
        return CuentaAtrasReserva._(r.inicio.add(a.ventanaCheckIn), a.ventanaCheckIn, 'para hacer check-in');
      case EstadoReserva.pausado:
        final hasta = r.pausaHasta ?? ahora;
        final total = r.pausaPomodoro ? a.pomodoroDescanso : a.duracionPausa;
        return CuentaAtrasReserva._(hasta, total, 'para volver al puesto');
      default:
        return CuentaAtrasReserva._(r.fin, r.periodo.duracion, 'hasta el fin de la reserva (${hhmm(r.fin)})');
    }
  }

  final DateTime objetivo;
  final Duration total;
  final String leyenda;

  Duration restante(DateTime ahora) {
    final d = objetivo.difference(ahora);
    return d.isNegative ? Duration.zero : d;
  }

  /// Fracción que queda (1 al empezar, 0 al vencer).
  double fraccion(DateTime ahora) {
    if (total.inSeconds <= 0) return 0;
    return (restante(ahora).inSeconds / total.inSeconds).clamp(0.0, 1.0).toDouble();
  }

  /// Últimos 5 minutos (o el último tercio si la ventana es más corta, en demo).
  bool porVencer(DateTime ahora) {
    final umbral = total < const Duration(minutes: 15)
        ? Duration(seconds: total.inSeconds ~/ 3)
        : const Duration(minutes: 5);
    return restante(ahora) <= umbral;
  }
}

/// Tarjeta fija de la reserva activa con cuenta atrás (RF-12, Test-10).
class TarjetaReservaActiva extends StatelessWidget {
  const TarjetaReservaActiva({
    super.key,
    required this.reserva,
    required this.ajustes,
    required this.ahora,
  });

  final Reserva reserva;
  final Ajustes ajustes;
  final DateTime ahora;

  @override
  Widget build(BuildContext context) {
    final estado = switch (reserva.estado) {
      EstadoReserva.ocupado => EstadoRecurso.ocupado,
      EstadoReserva.pausado => EstadoRecurso.pausado,
      _ => EstadoRecurso.reservado,
    };
    final cuenta = CuentaAtrasReserva.de(reserva, ajustes, ahora);
    final aviso = cuenta.porVencer(ahora);
    final base = colorEstado(estado);
    final color = (aviso || estado == EstadoRecurso.reservado) ? AppColors.ambarAviso : base;
    final colorTexto = color == AppColors.ambarAviso ? AppColors.ambarTexto : color;
    final textoChip = reserva.pausaPomodoro ? 'Descanso pomodoro' : null;

    return Card(
      key: const Key('tarjeta_reserva_activa'),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(height: 5, color: base == AppColors.ambarAviso ? AppColors.ambarAviso : base),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            child: Column(
              children: [
                chipRecurso(estado, texto: textoChip),
                const SizedBox(height: 10),
                Semantics(
                  liveRegion: true,
                  label: 'Quedan ${duracionTexto(cuenta.restante(ahora))} ${cuenta.leyenda}',
                  excludeSemantics: true,
                  child: Text(
                    cuentaAtras(cuenta.restante(ahora)),
                    key: const Key('cuenta_atras'),
                    style: TextStyle(
                      fontSize: 46,
                      fontWeight: FontWeight.w800,
                      color: colorTexto,
                    ),
                  ),
                ),
                Text(cuenta.leyenda, style: const TextStyle(color: AppColors.grisPizarra, fontSize: 13)),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: cuenta.fraccion(ahora),
                    minHeight: 7,
                    color: color,
                    backgroundColor: color.withAlpha(40),
                  ),
                ),
                if (reserva.estado == EstadoReserva.pausado && !reserva.pausaPomodoro) ...[
                  const SizedBox(height: 12),
                  ChipEstado(
                    texto: 'Pausas hoy ${reserva.pausasUsadas}/${ajustes.maxPausasDia}',
                    color: AppColors.azulTinta,
                    icono: Icons.pause_circle_outline,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
