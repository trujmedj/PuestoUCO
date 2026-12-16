import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';
import '../../ui/widgets/incidencias_recurso.dart';
import '../gestion/bloquear_dialogo.dart';
import 'reservar_puesto_sheet.dart';

/// CU-04 ConsultarMapaPuestos (mockup 3): cuadrícula por zona en tiempo real.
class MapaScreen extends ConsumerStatefulWidget {
  const MapaScreen({super.key});

  @override
  ConsumerState<MapaScreen> createState() => _MapaScreenState();
}

class _MapaScreenState extends ConsumerState<MapaScreen> {
  String? _zona;
  final Set<Caracteristica> _filtros = {};

  bool _cumple(PuestoVista p) => p.recurso.caracteristicas.containsAll(_filtros);

  @override
  Widget build(BuildContext context) {
    final zonas = ref.watch(zonasProvider);
    final esPersonal = ref.watch(sesionProvider).valueOrNull?.esPersonal ?? false;
    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Mapa de puestos',
        subtitulo: 'Biblioteca Rabanales',
        acciones: [
          if (!esPersonal)
          IconButton(
            tooltip: '¿Cuándo voy?',
            onPressed: () => context.go('/inicio/mejor-hora'),
            icon: const Icon(Icons.insights_outlined),
          ),
        ],
      ),
      body: Asincrono<List<String>>(
        valor: zonas,
        builder: (lista) {
          if (lista.isEmpty) return const Vacio(icono: Icons.map_outlined, texto: 'No hay zonas configuradas.');
          final zona = _zona ?? (lista.contains('B') ? 'B' : lista.first);
          return _contenido(context, lista, zona);
        },
      ),
    );
  }

  Widget _contenido(BuildContext context, List<String> zonas, String zona) {
    final puestos = ref.watch(puestosZonaProvider(zona));
    final esPersonal = ref.watch(sesionProvider).valueOrNull?.esPersonal ?? false;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
      children: [
        SegmentedButton<String>(
          segments: [for (final z in zonas) ButtonSegment(value: z, label: Text('Zona $z'))],
          selected: {zona},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _zona = s.first),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          children: [
            for (final c in Caracteristica.values)
              FilterChip(
                label: Text(textoCaracteristica(c)),
                avatar: Icon(_iconoCaracteristica(c), size: 16),
                selected: _filtros.contains(c),
                selectedColor: AppColors.verdeCampus.withAlpha(50),
                onSelected: (v) => setState(() => v ? _filtros.add(c) : _filtros.remove(c)),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Asincrono<List<PuestoVista>>(
          valor: puestos,
          builder: (lista) {
            final visibles = lista.where(_cumple).toList();
            final libres = visibles.where((p) => p.estado == EstadoRecurso.libre).toList();
            int contar(EstadoRecurso e) => visibles.where((p) => p.estado == e).length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Tarjeta(
                  padding: const EdgeInsets.all(12),
                  child: GridView.count(
                    crossAxisCount: 6,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    children: [
                      for (final p in lista)
                        _CeldaPuesto(
                          puesto: p,
                          atenuado: !_cumple(p),
                          onTap: () => _detalle(context, p, esPersonal),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final e in EstadoRecurso.values)
                      if (contar(e) > 0) chipRecurso(e, texto: '${textoEstadoRecurso(e)} · ${contar(e)}'),
                  ],
                ),
                const SizedBox(height: 8),
                const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.ambarTexto),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text('Puesto con incidencia abierta · Se actualiza en tiempo real',
                          style: TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!esPersonal && libres.isNotEmpty)
                  FilledButton.icon(
                    onPressed: () => mostrarReservarPuesto(context, libres.first.recurso),
                    icon: const Icon(Icons.event_seat_outlined),
                    label: Text('Reservar un puesto libre (${libres.first.recurso.codigo})'),
                  ),
                if (!esPersonal && libres.isEmpty) ...[
                  const CajaInfo(
                    texto: 'No hay puestos libres con estos filtros. Te avisamos cuando quede uno (alerta válida 2 h).',
                    color: AppColors.ambarAviso,
                    icono: Icons.hourglass_empty,
                  ),
                  const SizedBox(height: 10),
                  FilledButton.icon(
                    onPressed: () => ejecutar(
                      context,
                      () => ref.read(estudioRepositoryProvider).suscribirAlerta(zona, {..._filtros}),
                      exito: 'Te avisaremos cuando quede un hueco en la zona $zona.',
                    ),
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Avísame cuando haya hueco'),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  void _detalle(BuildContext context, PuestoVista p, bool esPersonal) {
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => _DetallePuesto(puesto: p, esPersonal: esPersonal, contextoPadre: context),
    );
  }
}

IconData _iconoCaracteristica(Caracteristica c) => switch (c) {
      Caracteristica.enchufe => Icons.power_outlined,
      Caracteristica.silencio => Icons.volume_off_outlined,
      Caracteristica.accesible => Icons.accessible,
    };

class _CeldaPuesto extends StatelessWidget {
  const _CeldaPuesto({required this.puesto, required this.atenuado, required this.onTap});

  final PuestoVista puesto;
  final bool atenuado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = colorEstado(puesto.estado);
    final textoColor = color == AppColors.ambarAviso ? AppColors.ambarTexto : color;
    return Semantics(
      button: true,
      label: 'Puesto ${puesto.recurso.codigo}, ${textoEstadoRecurso(puesto.estado)}'
          '${puesto.incidenciasAbiertas > 0 ? ', con incidencia' : ''}${puesto.esMio ? ', tu reserva' : ''}',
      excludeSemantics: true,
      child: Opacity(
        opacity: atenuado ? 0.3 : 1,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                decoration: BoxDecoration(
                  color: color.withAlpha(30),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: puesto.esMio ? AppColors.azulTinta : color, width: puesto.esMio ? 2.5 : 1.3),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(iconoEstado(puesto.estado), size: 15, color: textoColor),
                    FittedBox(
                      child: Text(puesto.recurso.codigo,
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: textoColor)),
                    ),
                  ],
                ),
              ),
              if (puesto.incidenciasAbiertas > 0)
                const Positioned(
                  right: -4,
                  top: -4,
                  child: CircleAvatar(
                    radius: 7,
                    backgroundColor: AppColors.ambarAviso,
                    child: Icon(Icons.priority_high, size: 10, color: Colors.black),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetallePuesto extends ConsumerWidget {
  const _DetallePuesto({required this.puesto, required this.esPersonal, required this.contextoPadre});

  final PuestoVista puesto;
  final bool esPersonal;
  final BuildContext contextoPadre;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = puesto.recurso;
    // Con varias incidencias la ficha puede no caber: se deja desplazar.
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(r.nombre, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700))),
              chipRecurso(puesto.estado, texto: puesto.esMio ? 'Tu reserva' : null),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            [textoCaracteristicas(r.caracteristicas), r.ubicacion].where((s) => s.isNotEmpty).join(' · '),
            style: const TextStyle(color: AppColors.grisPizarra),
          ),
          if (r.bloqueo != null && puesto.estado == EstadoRecurso.bloqueado) ...[
            const SizedBox(height: 10),
            CajaInfo(
              texto: 'Bloqueado hasta ${fechaHora(r.bloqueo!.fin)}${r.motivoBloqueo == null ? '' : ' · ${r.motivoBloqueo}'}',
              icono: Icons.block,
              color: AppColors.grisPizarra,
            ),
          ],
          if (puesto.incidenciasAbiertas > 0) ...[
            const SizedBox(height: 10),
            IncidenciasRecurso(recursoId: r.id, total: puesto.incidenciasAbiertas),
          ],
          const SizedBox(height: 16),
          if (esPersonal) ...[
            if (puesto.estado == EstadoRecurso.bloqueado)
              FilledButton.icon(
                onPressed: () async {
                  final ok = await ejecutar(context, () => ref.read(gestionRepositoryProvider).desbloquearPuesto(r.id),
                      exito: '${r.codigo} desbloqueado.');
                  if (ok && context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.lock_open),
                label: const Text('Desbloquear'),
              )
            else
              OutlinedButton.icon(
                onPressed: () async {
                  final hecho = await mostrarBloquearPuesto(context, ref, r);
                  if (hecho && context.mounted) Navigator.pop(context);
                },
                icon: const Icon(Icons.block),
                label: const Text('Bloquear puesto'),
              ),
          ] else if (puesto.estado != EstadoRecurso.bloqueado) ...[
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(context);
                if (contextoPadre.mounted) mostrarReservarPuesto(contextoPadre, r);
              },
              icon: const Icon(Icons.event_seat_outlined),
              label: Text(puesto.estado == EstadoRecurso.libre ? 'Reservar' : 'Reservar otra franja'),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () {
              final router = GoRouter.of(context);
              Navigator.pop(context);
              router.push('/incidencia/${r.id}');
            },
            icon: const Icon(Icons.report_problem_outlined),
            label: const Text('Reportar incidencia'),
          ),
        ],
      ),
      ),
    );
  }
}
