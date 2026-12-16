import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';
import '../../ui/widgets/tarjeta_reserva.dart';

/// Panel de inicio con las cinco funcionalidades (mockup 2).
class InicioScreen extends ConsumerWidget {
  const InicioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(sesionProvider).valueOrNull;
    final esPersonal = perfil?.esPersonal ?? false;
    final resumen = ref.watch(resumenInicioProvider);
    final ahora = ref.watch(ticMinutoProvider).valueOrNull ?? DateTime.now();
    final noLeidos = resumen.valueOrNull?.avisosNoLeidos ?? 0;

    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Hola, ${perfil?.nombrePila ?? ''}',
        subtitulo: 'Biblioteca Rabanales · hoy ${hhmm(ahora)}',
        acciones: [
          IconButton(
            tooltip: 'Avisos',
            onPressed: () => context.go('/perfil/avisos'),
            icon: Badge(
              isLabelVisible: noLeidos > 0,
              label: Text('$noLeidos'),
              child: const Icon(Icons.notifications_none),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          if (!esPersonal) const _ResumenReserva(),
          if (esPersonal) _TarjetaPersonal(resumen: resumen.valueOrNull),
          const SizedBox(height: 14),
          Asincrono<ResumenInicio>(
            valor: resumen,
            builder: (r) => Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Mosaico(
                        icono: Icons.chair_alt_outlined,
                        color: AppColors.verdeCampus,
                        titulo: 'Puestos',
                        detalle: '${r.puestosLibres} puestos libres',
                        onTap: () => context.go('/mapa'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Mosaico(
                        icono: Icons.groups_outlined,
                        color: AppColors.azulTinta,
                        titulo: 'Salas de grupo',
                        detalle: '${r.salasLibres} salas libres ahora',
                        onTap: () => context.go('/inicio/salas'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _Mosaico(
                        icono: Icons.inventory_2_outlined,
                        color: AppColors.ambarAviso,
                        titulo: 'Préstamo',
                        detalle: '${r.materialDisponible} objetos disponibles',
                        onTap: () => context.go('/inicio/material'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      // El personal no tiene objetos propios: ve las incidencias.
                      child: esPersonal
                          ? _Mosaico(
                              icono: Icons.report_problem_outlined,
                              color: AppColors.rojoOcupado,
                              titulo: 'Incidencias',
                              detalle: r.incidenciasAbiertas == 1
                                  ? '1 incidencia abierta'
                                  : '${r.incidenciasAbiertas} incidencias abiertas',
                              onTap: () => context.go('/gestion'),
                            )
                          : _Mosaico(
                              icono: Icons.sell_outlined,
                              color: AppColors.rojoOcupado,
                              titulo: 'Mis objetos',
                              detalle: r.objetosPerdidos > 0
                                  ? '${r.objetosPerdidos} marcado como perdido'
                                  : '${r.misObjetos} pegatinas vinculadas',
                              onTap: () => context.go('/inicio/objetos'),
                            ),
                    ),
                  ],
                ),
                if (!esPersonal) ...[
                const SizedBox(height: 12),
                Tarjeta(
                  onTap: () => context.go('/inicio/estudio'),
                  child: Row(
                    children: [
                      _IconoRedondo(icono: Icons.timer_outlined, color: AppColors.verdeCampus),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Mi estudio', style: TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              'Racha de ${r.rachaDias} días · ${duracionTexto(Duration(minutes: r.minutosSemana))} esta semana',
                              style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra),
                            ),
                          ],
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Tarjeta(
                  onTap: () => context.go('/inicio/mejor-hora'),
                  child: const Row(
                    children: [
                      _IconoRedondo(icono: Icons.insights_outlined, color: AppColors.azulTinta),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('¿Cuándo voy?', style: TextStyle(fontWeight: FontWeight.w700)),
                            Text('Las franjas con más probabilidad de encontrar sitio',
                                style: TextStyle(fontSize: 12.5, color: AppColors.grisPizarra)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right),
                    ],
                  ),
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

class _ResumenReserva extends ConsumerWidget {
  const _ResumenReserva();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reserva = ref.watch(miReservaPuestoProvider).valueOrNull;
    if (reserva == null) {
      return Tarjeta(
        onTap: () => context.go('/mapa'),
        child: const Row(
          children: [
            _IconoRedondo(icono: Icons.event_seat_outlined, color: AppColors.verdeCampus),
            SizedBox(width: 12),
            Expanded(
              child: Text('No tienes ninguna reserva activa. Busca un puesto libre en el mapa.',
                  style: TextStyle(fontSize: 13.5)),
            ),
            Icon(Icons.chevron_right),
          ],
        ),
      );
    }
    final recurso = ref.watch(recursoProvider(reserva.recursoId)).valueOrNull;
    final ajustes = ref.watch(ajustesActualesProvider);
    final ahora = ref.watch(ticProvider).valueOrNull ?? DateTime.now();
    final cuenta = CuentaAtrasReserva.de(reserva, ajustes, ahora);
    final estado = switch (reserva.estado) {
      EstadoReserva.ocupado => EstadoRecurso.ocupado,
      EstadoReserva.pausado => EstadoRecurso.pausado,
      _ => EstadoRecurso.reservado,
    };
    final colorBorde = cuenta.porVencer(ahora) || estado == EstadoRecurso.reservado
        ? AppColors.ambarAviso
        : colorEstado(estado);
    final pista = switch (reserva.estado) {
      EstadoReserva.reservado => 'Check-in antes de',
      EstadoReserva.pausado => 'Vuelve antes de',
      _ => 'Termina en',
    };
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.go('/reservas'),
        child: Container(
          decoration: BoxDecoration(border: Border(left: BorderSide(color: colorBorde, width: 5))),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                      child: Text('Tu reserva activa', style: TextStyle(fontSize: 12, color: AppColors.grisPizarra))),
                  chipRecurso(estado),
                ],
              ),
              Text(
                '${recurso?.nombre ?? ''} · ${recurso?.planta ?? ''}',
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Text('$pista ', style: const TextStyle(fontSize: 13)),
                  Text(cuentaAtras(cuenta.restante(ahora)),
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 18,
                          color: colorBorde == AppColors.ambarAviso ? AppColors.ambarTexto : colorBorde)),
                  const Spacer(),
                  if (reserva.estado != EstadoReserva.ocupado)
                    const Row(
                      children: [
                        Icon(Icons.contactless_outlined, size: 16, color: AppColors.verdeCampus),
                        SizedBox(width: 4),
                        Text('Toca la etiqueta',
                            style: TextStyle(color: AppColors.verdeCampus, fontWeight: FontWeight.w600, fontSize: 12.5)),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TarjetaPersonal extends StatelessWidget {
  const _TarjetaPersonal({required this.resumen});

  final ResumenInicio? resumen;

  @override
  Widget build(BuildContext context) {
    final n = resumen?.incidenciasAbiertas ?? 0;
    return Tarjeta(
      onTap: () => context.go('/gestion'),
      child: Row(
        children: [
          const _IconoRedondo(icono: Icons.admin_panel_settings_outlined, color: AppColors.azulTinta),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Gestión de biblioteca', style: TextStyle(fontWeight: FontWeight.w700)),
                Text('$n incidencias abiertas · bloqueos, préstamos y ocupación',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra)),
              ],
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}

class _Mosaico extends StatelessWidget {
  const _Mosaico({
    required this.icono,
    required this.color,
    required this.titulo,
    required this.detalle,
    required this.onTap,
  });

  final IconData icono;
  final Color color;
  final String titulo;
  final String detalle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      onTap: onTap,
      child: SizedBox(
        height: 104,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _IconoRedondo(icono: icono, color: color),
            const Spacer(),
            Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(detalle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
          ],
        ),
      ),
    );
  }
}

class _IconoRedondo extends StatelessWidget {
  const _IconoRedondo({required this.icono, required this.color});

  final IconData icono;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: color.withAlpha(36), shape: BoxShape.circle),
      child: Icon(icono, color: color == AppColors.ambarAviso ? AppColors.ambarTexto : color, size: 22),
    );
  }
}
