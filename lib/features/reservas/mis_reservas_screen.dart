import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';
import '../../ui/widgets/tarjeta_reserva.dart';

/// «Mis reservas»: reserva activa con cuenta atrás (mockup 4), salas,
/// préstamos e historial con strikes (CU-11).
class MisReservasScreen extends ConsumerWidget {
  const MisReservasScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reserva = ref.watch(miReservaPuestoProvider);
    final recurso = reserva.valueOrNull == null ? null : ref.watch(recursoProvider(reserva.valueOrNull!.recursoId)).valueOrNull;
    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Mi reserva',
        subtitulo: recurso == null ? 'Puestos, salas y préstamos' : '${recurso.nombre} · ${recurso.ubicacion}',
        acciones: [
          IconButton(
            tooltip: 'Avisos',
            onPressed: () => context.go('/perfil/avisos'),
            icon: const Icon(Icons.notifications_none),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          Asincrono<Reserva?>(
            valor: reserva,
            builder: (r) => r == null ? const _SinReserva() : _ReservaActiva(reserva: r, recurso: recurso),
          ),
          const _InvitacionesYSalas(),
          const _MisPrestamos(),
          const _Historial(),
        ],
      ),
    );
  }
}

class _SinReserva extends StatelessWidget {
  const _SinReserva();

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      child: Column(
        children: [
          const Vacio(icono: Icons.event_seat_outlined, texto: 'No tienes ninguna reserva de puesto activa.'),
          FilledButton.icon(
            onPressed: () => context.go('/mapa'),
            icon: const Icon(Icons.map_outlined),
            label: const Text('Buscar puesto en el mapa'),
          ),
        ],
      ),
    );
  }
}

class _ReservaActiva extends ConsumerWidget {
  const _ReservaActiva({required this.reserva, required this.recurso});

  final Reserva reserva;
  final Recurso? recurso;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ajustes = ref.watch(ajustesActualesProvider);
    final ahora = ref.watch(ticProvider).valueOrNull ?? DateTime.now();
    final repo = ref.read(puestosRepositoryProvider);
    final pausasHoy = ref.watch(_pausasHoyProvider).valueOrNull ?? 0;
    final quedanPausas = ajustes.maxPausasDia - pausasHoy;

    Future<void> liberar() async {
      final si = await confirmar(context,
          titulo: reserva.estado == EstadoReserva.reservado ? '¿Cancelar la reserva?' : '¿Liberar el puesto?',
          texto: 'El puesto quedará libre para otras personas.',
          si: reserva.estado == EstadoReserva.reservado ? 'Cancelar reserva' : 'Me voy',
          peligroso: true);
      if (si && context.mounted) {
        await ejecutar(context, () => repo.liberar(reserva.id), exito: 'Puesto liberado. ¡Hasta pronto!');
      }
    }

    Future<void> ampliar() async {
      final extra = await showDialog<Duration>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Ampliar reserva'),
          children: [
            for (final m in [30, 60, 90])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, Duration(minutes: m)),
                child: Text('+ ${duracionTexto(Duration(minutes: m))}'),
              ),
          ],
        ),
      );
      if (extra != null && context.mounted) {
        await ejecutar(context, () => repo.ampliarReserva(reserva.id, extra),
            exito: 'Reserva ampliada ${duracionTexto(extra)}.');
      }
    }

    final pista = switch (reserva.estado) {
      EstadoReserva.reservado =>
        'Toca la etiqueta del puesto con tu móvil para confirmar que has llegado.',
      EstadoReserva.pausado => reserva.pausaPomodoro
          ? 'Descanso del pomodoro: no cuenta como pausa del día.'
          : 'Toca la etiqueta al volver para reanudar. Si no vuelves, el puesto se libera.',
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TarjetaReservaActiva(reserva: reserva, ajustes: ajustes, ahora: ahora),
        const SizedBox(height: 12),
        Tarjeta(
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: AppColors.verdeCampus.withAlpha(36),
                child: const Icon(Icons.chair_alt_outlined, color: AppColors.verdeCampus),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(recurso?.nombre ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      [
                        if (recurso != null) textoCaracteristicas(recurso!.caracteristicas),
                        '${hhmm(reserva.inicio)} – ${hhmm(reserva.fin)}',
                        if (!mismoDia(reserva.inicio, ahora)) fechaCorta(reserva.inicio),
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (pista != null)
          CajaInfo(
            texto: pista,
            icono: Icons.contactless_outlined,
            color: reserva.estado == EstadoReserva.reservado ? AppColors.ambarAviso : AppColors.azulTinta,
          ),
        if (reserva.estado == EstadoReserva.ocupado) ...[
          Tarjeta(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                ChipEstado(
                  texto: 'Pausas hoy $pausasHoy/${ajustes.maxPausasDia}',
                  color: AppColors.azulTinta,
                  icono: Icons.pause_circle_outline,
                ),
                const SizedBox(width: 10),
                Text('Máx. ${ajustes.duracionPausa.inMinutes} min por pausa',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.azulTinta),
            onPressed: quedanPausas > 0
                ? () async {
                    await ejecutar(context, () => repo.pausar(reserva.id),
                        exito: 'Puesto pausado ${ajustes.duracionPausa.inMinutes} min.');
                    ref.invalidate(_pausasHoyProvider);
                  }
                : null,
            icon: const Icon(Icons.pause_circle_outline),
            label: Text(quedanPausas > 0 ? 'Pausar ${ajustes.duracionPausa.inMinutes} min' : 'Sin pausas hoy'),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => context.go('/inicio/estudio'),
            icon: const Icon(Icons.timer_outlined),
            label: const Text('Pomodoro'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(onPressed: ampliar, icon: const Icon(Icons.add), label: const Text('Ampliar')),
              ),
              const SizedBox(width: 10),
              Expanded(child: BotonPeligro(texto: 'Liberar puesto', onPressed: liberar)),
            ],
          ),
        ],
        if (reserva.estado == EstadoReserva.reservado) ...[
          const SizedBox(height: 16),
          BotonPeligro(texto: 'Cancelar reserva', onPressed: liberar),
        ],
        if (reserva.estado == EstadoReserva.pausado) ...[
          const SizedBox(height: 16),
          OutlinedButton(onPressed: liberar, child: const Text('Liberar puesto')),
        ],
      ],
    );
  }
}

final _pausasHoyProvider = FutureProvider.autoDispose<int>((ref) {
  ref.watch(miReservaPuestoProvider);
  return ref.watch(puestosRepositoryProvider).pausasHoy();
});

class _InvitacionesYSalas extends ConsumerWidget {
  const _InvitacionesYSalas();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salas = ref.watch(misReservasSalaProvider).valueOrNull ?? const [];
    if (salas.isEmpty) return const SizedBox.shrink();
    final repo = ref.read(salasRepositoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TituloSeccion('Salas de grupo'),
        for (final s in salas)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Tarjeta(
              onTap: () => context.go('/inicio/salas/${s.sala.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.groups_outlined, color: AppColors.azulTinta),
                      const SizedBox(width: 8),
                      Expanded(child: Text(s.sala.nombre, style: const TextStyle(fontWeight: FontWeight.w700))),
                      chipRecurso(
                        s.reserva.estado == EstadoReserva.ocupado ? EstadoRecurso.ocupado : EstadoRecurso.reservado,
                        texto: s.reserva.estado == EstadoReserva.ocupado ? 'Confirmada' : 'Pendiente de quórum',
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${fechaCorta(s.reserva.inicio)} · ${hhmm(s.reserva.inicio)}–${hhmm(s.reserva.fin)} · '
                    'llegadas ${s.llegadas}/${s.reserva.quorum}',
                    style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra),
                  ),
                  if (s.yo.estado == EstadoMiembro.pendiente) ...[
                    const SizedBox(height: 10),
                    Text('Te ha invitado ${s.miembros.first.nombre}.'),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => ejecutar(context, () => repo.responderInvitacion(s.reserva.id, false),
                                exito: 'Invitación rechazada.'),
                            child: const Text('Rechazar'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => ejecutar(context, () => repo.responderInvitacion(s.reserva.id, true),
                                exito: 'Invitación aceptada.'),
                            child: const Text('Aceptar'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _MisPrestamos extends ConsumerWidget {
  const _MisPrestamos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(misPrestamosProvider).valueOrNull ?? const [];
    if (lista.isEmpty) return const SizedBox.shrink();
    final ahora = ref.watch(ticProvider).valueOrNull ?? DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TituloSeccion('Préstamos'),
        for (final p in lista)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Tarjeta(
              onTap: () => context.go('/inicio/material/${p.recurso.id}'),
              child: Row(
                children: [
                  Icon(iconoCategoria(p.recurso.categoria), color: AppColors.azulTinta),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(p.recurso.nombre, style: const TextStyle(fontWeight: FontWeight.w700)),
                        Text(_textoPrestamo(p.prestamo, ahora),
                            style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra)),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

String _textoPrestamo(Prestamo p, DateTime ahora) {
  switch (p.estado) {
    case EstadoPrestamo.reservado:
      return 'Recógelo antes de las ${hhmm(p.recogerAntes!)}';
    case EstadoPrestamo.activo:
      if (p.retrasado(ahora)) return 'Retrasado: devuélvelo cuanto antes';
      return 'Devuélvelo antes de las ${hhmm(p.plazo!)} (${cuentaAtras(p.plazo!.difference(ahora))})';
    case EstadoPrestamo.pendienteRevision:
      return 'Devuelto · pendiente de revisión';
    default:
      return '';
  }
}

class _Historial extends ConsumerWidget {
  const _Historial();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final historial = ref.watch(historialProvider);
    final strikes = ref.watch(strikesProvider).valueOrNull ?? const [];
    final perfil = ref.watch(sesionProvider).valueOrNull;
    final ahora = ref.watch(ticProvider).valueOrNull ?? DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TituloSeccion('Historial'),
        Tarjeta(
          child: Row(
            children: [
              ChipEstado(
                texto: 'Strikes vigentes: ${strikes.length}',
                color: strikes.isEmpty ? AppColors.verdeCampus : AppColors.ambarAviso,
                icono: strikes.isEmpty ? Icons.verified_outlined : Icons.warning_amber_rounded,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  perfil != null && perfil.penalizado(ahora)
                      ? 'Reservas bloqueadas hasta el ${fechaHora(perfil.bloqueadoHasta!)}'
                      : '3 no-shows en 14 días bloquean las reservas 48 h',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
        for (final s in strikes)
          ListTile(
            dense: true,
            leading: const Icon(Icons.warning_amber_rounded, color: AppColors.ambarTexto),
            title: Text(s.motivo == MotivoStrike.noShow ? 'No-show en ${s.recursoCodigo}' : 'Retraso en ${s.recursoCodigo}'),
            subtitle: Text(fechaHora(s.fecha)),
          ),
        const SizedBox(height: 8),
        Asincrono<List<Reserva>>(
          valor: historial,
          builder: (lista) {
            if (lista.isEmpty) return const Vacio(icono: Icons.history, texto: 'Todavía no tienes reservas pasadas.');
            return Card(
              child: Column(
                children: [
                  for (final r in lista.take(15))
                    ListTile(
                      leading: Icon(
                        r.tipo == TipoRecurso.sala ? Icons.groups_outlined : Icons.chair_alt_outlined,
                        color: r.motivo == MotivoLiberacion.noShow ? AppColors.rojoOcupado : AppColors.azulTinta,
                      ),
                      title: Text(ref.watch(recursoProvider(r.recursoId)).valueOrNull?.nombre ?? ''),
                      subtitle: Text('${fechaCorta(r.inicio)} · ${hhmm(r.inicio)}–${hhmm(r.finReal ?? r.fin)}'),
                      trailing: Text(textoMotivo(r.motivo, r.estado),
                          style: TextStyle(
                              fontSize: 12,
                              color: r.motivo == MotivoLiberacion.noShow ? AppColors.rojoOcupado : AppColors.grisPizarra)),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
