import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// CU-32 ConsultarMejorHora: media móvil de 4 semanas por zona y franja.
class MejorHoraScreen extends ConsumerStatefulWidget {
  const MejorHoraScreen({super.key});

  @override
  ConsumerState<MejorHoraScreen> createState() => _MejorHoraScreenState();
}

class _MejorHoraScreenState extends ConsumerState<MejorHoraScreen> {
  String? _zona;

  @override
  Widget build(BuildContext context) {
    final datos = ref.watch(mejorHoraProvider);
    final hoy = ref.watch(relojProvider)();
    return Scaffold(
      appBar: BarraPuesto(titulo: '¿Cuándo voy?', subtitulo: 'Previsión para hoy, ${fechaCorta(hoy)}'),
      body: Asincrono<RecomendacionesHora?>(
        valor: datos,
        builder: (r) {
          if (r == null) {
            return const Vacio(
                icono: Icons.insights_outlined,
                texto: 'Todavía no hay datos suficientes (hacen falta al menos dos semanas de uso).');
          }
          final zonas = r.ocupacion.keys.toList()..sort();
          final zona = _zona ?? zonas.first;
          final horas = r.ocupacion[zona] ?? const <int, double>{};
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              const Text('Mejores franjas para encontrar sitio',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.azulTinta, fontSize: 15.5)),
              const SizedBox(height: 10),
              for (var i = 0; i < r.mejores.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Tarjeta(
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: AppColors.verdeCampus,
                          child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Zona ${r.mejores[i].zona} · ${dosCifras(r.mejores[i].hora)}:00 – ${dosCifras(r.mejores[i].hora + 1)}:00',
                                  style: const TextStyle(fontWeight: FontWeight.w700)),
                              Text('${porcentaje(r.mejores[i].probabilidadLibre)} de probabilidad de encontrar sitio',
                                  style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              const Text('Ocupación media por hora',
                  style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.azulTinta, fontSize: 15.5)),
              const SizedBox(height: 10),
              SegmentedButton<String>(
                segments: [for (final z in zonas) ButtonSegment(value: z, label: Text('Zona $z'))],
                selected: {zona},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _zona = s.first),
              ),
              const SizedBox(height: 12),
              Tarjeta(
                child: Column(
                  children: [
                    for (final e in horas.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 48,
                              child: Text('${dosCifras(e.key)}:00',
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: e.key == hoy.hour ? FontWeight.w800 : null,
                                      color: AppColors.grisPizarra)),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: e.value,
                                  minHeight: 12,
                                  color: e.value > 0.75
                                      ? AppColors.rojoOcupado
                                      : e.value > 0.5
                                          ? AppColors.ambarAviso
                                          : AppColors.verdeCampus,
                                  backgroundColor: AppColors.grisPapel,
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 44,
                              child: Text(porcentaje(e.value),
                                  textAlign: TextAlign.right, style: const TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const CajaInfo(
                texto: 'Se calcula con la ocupación real (con check-in) de los mismos días de la semana de las últimas 4 semanas.',
              ),
            ],
          );
        },
      ),
    );
  }
}
