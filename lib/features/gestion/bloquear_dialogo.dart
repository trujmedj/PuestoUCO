import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formato.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// CU-12 BloquearPuesto: motivo y periodo. Devuelve true si se bloqueó.
Future<bool> mostrarBloquearPuesto(BuildContext context, WidgetRef ref, Recurso puesto) async {
  final ahora = ref.read(relojProvider)();
  final opciones = <String, DateTime>{
    '1 hora': ahora.add(const Duration(hours: 1)),
    '4 horas': ahora.add(const Duration(hours: 4)),
    'Resto del día': DateTime(ahora.year, ahora.month, ahora.day, 23, 59),
    'Hasta mañana a esta hora': ahora.add(const Duration(days: 1)),
  };
  var motivo = motivosBloqueo.first;
  var periodo = opciones.keys.first;

  final confirmado = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text('Bloquear ${puesto.codigo}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Motivo', style: TextStyle(fontWeight: FontWeight.w600)),
            Wrap(
              spacing: 6,
              children: [
                for (final m in motivosBloqueo)
                  ChoiceChip(label: Text(m), selected: motivo == m, onSelected: (_) => setState(() => motivo = m)),
              ],
            ),
            const SizedBox(height: 12),
            const Text('Periodo', style: TextStyle(fontWeight: FontWeight.w600)),
            Wrap(
              spacing: 6,
              children: [
                for (final o in opciones.keys)
                  ChoiceChip(label: Text(o), selected: periodo == o, onSelected: (_) => setState(() => periodo = o)),
              ],
            ),
            Text('Hasta ${fechaHora(opciones[periodo]!)}', style: const TextStyle(fontSize: 12.5)),
            const SizedBox(height: 4),
            const Text('Se cancelarán las reservas afectadas y se avisará a sus usuarios.',
                style: TextStyle(fontSize: 12.5)),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Bloquear')),
        ],
      ),
    ),
  );
  if (confirmado != true || !context.mounted) return false;
  return ejecutar(
    context,
    () => ref.read(gestionRepositoryProvider).bloquearPuesto(puesto.id, motivo, opciones[periodo]!),
    exito: '${puesto.codigo} bloqueado ($motivo).',
  );
}
