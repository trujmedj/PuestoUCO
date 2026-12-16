import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// Listado de salas de estudio de grupo (CU-14).
class SalasScreen extends ConsumerWidget {
  const SalasScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salas = ref.watch(salasProvider);
    final mias = ref.watch(misReservasSalaProvider).valueOrNull ?? const [];
    final ahora = ref.watch(ticMinutoProvider).valueOrNull ?? DateTime.now();
    return Scaffold(
      appBar: const BarraPuesto(titulo: 'Salas de grupo', subtitulo: 'Planta 1 · reserva con tu grupo'),
      body: Asincrono<List<SalaVista>>(
        valor: salas,
        builder: (lista) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
          children: [
            const CajaInfo(
              texto: 'Reserva indicando los miembros. Si no llegan al menos 2 en los primeros 15 min, la sala se libera.',
            ),
            const SizedBox(height: 12),
            for (final s in lista)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Tarjeta(
                  onTap: () => context.go('/inicio/salas/${s.sala.id}'),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: AppColors.azulTinta.withAlpha(30),
                        child: const Icon(Icons.groups_outlined, color: AppColors.azulTinta),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.sala.nombre, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              'Capacidad ${s.sala.capacidad} · ${_textoOcupacion(s, ahora)}',
                              style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra),
                            ),
                            if (mias.any((m) => m.sala.id == s.sala.id))
                              const Padding(
                                padding: EdgeInsets.only(top: 4),
                                child: Text('Tienes una reserva aquí',
                                    style: TextStyle(fontSize: 12, color: AppColors.verdeCampus, fontWeight: FontWeight.w600)),
                              ),
                          ],
                        ),
                      ),
                      chipRecurso(s.estado),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _textoOcupacion(SalaVista s, DateTime ahora) {
  final hoy = s.ocupados.where((p) => mismoDia(p.inicio, ahora)).toList();
  if (hoy.isEmpty) return 'libre todo el día';
  return 'reservada ${hoy.map((p) => '${hhmm(p.inicio)}–${hhmm(p.fin)}').join(', ')}';
}
