import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config.dart';
import '../../core/formato.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';
import '../objetos/mis_objetos_screen.dart' show grabarEtiqueta;

/// El personal graba (o sustituye) la etiqueta NFC de un puesto, sala o
/// material. Se genera un token aleatorio nuevo: la etiqueta anterior deja de
/// funcionar, lo que sirve para cambiar una pegatina rota o copiada.
Future<void> grabarEtiquetaRecurso(BuildContext context, WidgetRef ref, Recurso recurso) async {
  final si = await confirmar(
    context,
    titulo: 'Grabar etiqueta de ${recurso.codigo}',
    texto: 'Se grabará un identificador nuevo en la pegatina NFC de ${recurso.nombre}. '
        'Si ya tenía una, la anterior dejará de funcionar.',
    si: 'Continuar',
  );
  if (!si || !context.mounted) return;
  final token = ref.read(materialRepositoryProvider).nuevoTokenEtiqueta();
  final grabada = await grabarEtiqueta(context, ref, AppConfig.urlEtiqueta(token));
  if (!grabada || !context.mounted) return;
  await ejecutar(
    context,
    () => ref.read(gestionRepositoryProvider).vincularEtiqueta(recurso.id, token),
    exito: 'Etiqueta de ${recurso.codigo} grabada.',
  );
}

/// Horario de la biblioteca: limita reservas y ampliaciones.
class TarjetaHorario extends ConsumerWidget {
  const TarjetaHorario({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ajustes = ref.watch(ajustesActualesProvider);

    Future<void> cambiar() async {
      final abre = await showTimePicker(
        context: context,
        helpText: 'Hora de apertura',
        initialTime: TimeOfDay(hour: ajustes.aperturaMin ~/ 60, minute: ajustes.aperturaMin % 60),
      );
      if (abre == null || !context.mounted) return;
      final cierra = await showTimePicker(
        context: context,
        helpText: 'Hora de cierre',
        initialTime: TimeOfDay(hour: ajustes.cierreMin ~/ 60, minute: ajustes.cierreMin % 60),
      );
      if (cierra == null || !context.mounted) return;
      final a = abre.hour * 60 + abre.minute;
      final c = cierra.hour * 60 + cierra.minute;
      await ejecutar(
        context,
        () => ref.read(gestionRepositoryProvider).setHorario(a, c),
        exito: 'Horario actualizado: ${hhmmDeMinutos(a)}–${hhmmDeMinutos(c)}.',
      );
    }

    return Tarjeta(
      child: Row(
        children: [
          const Icon(Icons.schedule),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Horario de la biblioteca', style: TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  '${hhmmDeMinutos(ajustes.aperturaMin)} – ${hhmmDeMinutos(ajustes.cierreMin)} · '
                  'ninguna reserva ni ampliación pasa del cierre',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ],
            ),
          ),
          TextButton(onPressed: cambiar, child: const Text('Cambiar')),
        ],
      ),
    );
  }
}
