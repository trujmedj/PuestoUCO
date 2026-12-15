import 'package:material_ui/material_ui.dart';

import '../../core/ajustes.dart';
import '../../core/formato.dart';
import '../../domain/modelos.dart';
import 'comunes.dart';

/// CU-18: elige cuánto ampliar una reserva. Solo ofrece lo que cabe antes del
/// cierre de la biblioteca (el servidor lo vuelve a comprobar).
Future<Duration?> elegirAmpliacion(
  BuildContext context,
  Reserva reserva,
  Ajustes ajustes, {
  List<int> minutos = const [30, 60, 90],
}) async {
  final cierre = ajustes.cierre(reserva.inicio);
  final restante = cierre.difference(reserva.fin).inMinutes;
  if (restante < 15) {
    mostrarMensaje(context, 'Tu reserva ya llega hasta el cierre de la biblioteca (${hhmm(cierre)}).', error: true);
    return null;
  }
  final opciones = minutos.where((m) => m <= restante).toList();
  final hastaCierre = (restante ~/ 15) * 15;
  final anadirCierre = opciones.isEmpty || hastaCierre > opciones.last;

  return showDialog<Duration>(
    context: context,
    builder: (c) => SimpleDialog(
      title: const Text('Ampliar reserva'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('La biblioteca cierra a las ${hhmm(cierre)}.', style: const TextStyle(fontSize: 13)),
        ),
        for (final m in opciones)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, Duration(minutes: m)),
            child: Text('+ ${duracionTexto(Duration(minutes: m))} (hasta las ${hhmm(reserva.fin.add(Duration(minutes: m)))})'),
          ),
        if (anadirCierre)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, Duration(minutes: hastaCierre)),
            child: Text('Hasta el cierre (${hhmm(reserva.fin.add(Duration(minutes: hastaCierre)))})'),
          ),
      ],
    ),
  );
}
