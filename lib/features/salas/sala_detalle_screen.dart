import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';
import '../puestos/reservar_puesto_sheet.dart';

/// Sala de grupo con miembros y llegadas (mockup 7, CU-14 a CU-18).
class SalaDetalleScreen extends ConsumerWidget {
  const SalaDetalleScreen({super.key, required this.salaId});

  final String salaId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salas = ref.watch(salasProvider).valueOrNull ?? const [];
    SalaVista? vista;
    for (final s in salas) {
      if (s.sala.id == salaId) vista = s;
    }
    final mias = (ref.watch(misReservasSalaProvider).valueOrNull ?? const <ReservaSalaVista>[])
        .where((m) => m.sala.id == salaId)
        .toList();
    final mia = mias.isEmpty ? null : mias.first;
    final ahora = ref.watch(ticProvider).valueOrNull ?? DateTime.now();
    final ajustes = ref.watch(ajustesActualesProvider);

    if (vista == null) {
      return const Scaffold(appBar: BarraPuesto(titulo: 'Sala'), body: Center(child: CircularProgressIndicator()));
    }
    final sala = vista.sala;

    return Scaffold(
      appBar: BarraPuesto(
        titulo: sala.nombre,
        subtitulo: mia == null
            ? '${sala.planta} · capacidad ${sala.capacidad}'
            : '${sala.planta} · capacidad ${sala.capacidad} · ${hhmm(mia.reserva.inicio)} – ${hhmm(mia.reserva.fin)}',
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          if (mia == null) ...[
            Tarjeta(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(child: Text('Estado ahora', style: TextStyle(fontWeight: FontWeight.w700))),
                      chipRecurso(vista.estado),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (vista.ocupados.isEmpty)
                    const Text('Sin reservas en las próximas 48 h.')
                  else
                    for (final p in vista.ocupados)
                      Text('• ${mismoDia(p.inicio, ahora) ? 'Hoy' : fechaCorta(p.inicio)} ${hhmm(p.inicio)} – ${hhmm(p.fin)}'),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (_) => SelectorFranja(recurso: sala),
              ),
              icon: const Icon(Icons.event_available),
              label: const Text('Reservar esta sala'),
            ),
          ] else
            _ReservaSala(vista: mia, ahora: ahora, ventanaQuorum: ajustes.ventanaQuorum),
        ],
      ),
    );
  }
}

class _ReservaSala extends ConsumerWidget {
  const _ReservaSala({required this.vista, required this.ahora, required this.ventanaQuorum});

  final ReservaSalaVista vista;
  final DateTime ahora;
  final Duration ventanaQuorum;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = vista.reserva;
    final repo = ref.read(salasRepositoryProvider);
    final confirmada = r.estado == EstadoReserva.ocupado;
    final control = r.inicio.add(ventanaQuorum);
    final antesDeEmpezar = ahora.isBefore(r.inicio);

    Future<void> invitar() async {
      final controlador = TextEditingController();
      final correo = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Invitar miembros'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controlador,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(hintText: 'correo@uco.es'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: AppConfig.urlInvitacion(r.id)));
                  Navigator.pop(c);
                  mostrarMensaje(context, 'Enlace de invitación copiado.');
                },
                icon: const Icon(Icons.link),
                label: const Text('Copiar enlace'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, controlador.text), child: const Text('Invitar')),
          ],
        ),
      );
      if (correo != null && correo.trim().isNotEmpty && context.mounted) {
        await ejecutar(context, () => repo.invitar(r.id, [correo]), exito: 'Invitación enviada.');
      }
    }

    Future<void> ampliar() async {
      final extra = await showDialog<Duration>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Ampliar reserva'),
          children: [
            for (final m in [30, 60])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, Duration(minutes: m)),
                child: Text('+ ${duracionTexto(Duration(minutes: m))}'),
              ),
          ],
        ),
      );
      if (extra != null && context.mounted) {
        await ejecutar(context, () => ref.read(puestosRepositoryProvider).ampliarReserva(r.id, extra),
            exito: 'Reserva ampliada.');
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                      child: Text('Quórum de llegada', style: TextStyle(fontWeight: FontWeight.w700))),
                  ChipEstado(
                    texto: confirmada ? 'Confirmada' : 'Pendiente',
                    color: confirmada ? AppColors.verdeCampus : AppColors.ambarAviso,
                    icono: confirmada ? Icons.check_circle_outline : Icons.schedule,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('${vista.llegadas}',
                      style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: AppColors.azulTinta)),
                  Text(' / ${r.quorum}', style: const TextStyle(fontSize: 18, color: AppColors.grisPizarra)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('llegadas necesarias\n(quórum ${r.quorum} de ${vista.miembros.length})',
                        style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
                  ),
                  if (!confirmada)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(antesDeEmpezar ? 'Empieza en' : 'Se libera en',
                            style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
                        Text(
                          cuentaAtras((antesDeEmpezar ? r.inicio : control).difference(ahora)),
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18, color: AppColors.ambarTexto),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: r.quorum == 0 ? 1.0 : (vista.llegadas / r.quorum).clamp(0.0, 1.0).toDouble(),
                minHeight: 6,
                borderRadius: BorderRadius.circular(6),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: Text('Miembros', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
              for (final m in vista.miembros)
                ListTile(
                  leading: Icon(
                    m.estado == EstadoMiembro.llegado ? Icons.check_circle_outline : Icons.schedule,
                    color: m.estado == EstadoMiembro.llegado ? AppColors.verdeCampus : AppColors.ambarTexto,
                  ),
                  title: Text(m.nombre + (m.usuarioId == vista.yo.usuarioId ? ' (tú)' : '')),
                  subtitle: Text(_textoMiembro(m)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (vista.soyOrganizador)
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                    onPressed: invitar, icon: const Icon(Icons.mail_outline), label: const Text('Invitar')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(onPressed: ampliar, icon: const Icon(Icons.add), label: const Text('Ampliar')),
              ),
            ],
          ),
        const SizedBox(height: 10),
        if (vista.yo.estado != EstadoMiembro.llegado)
          FilledButton.icon(
            onPressed: () => context.push('/escanear'),
            icon: const Icon(Icons.contactless_outlined),
            label: const Text('Confirmar mi llegada'),
          ),
        if (vista.soyOrganizador) ...[
          const SizedBox(height: 10),
          BotonPeligro(
            texto: 'Cancelar reserva',
            onPressed: () async {
              final si = await confirmar(context,
                  titulo: '¿Cancelar la reserva de sala?',
                  texto: 'Se avisará a los miembros.',
                  si: 'Cancelar reserva',
                  peligroso: true);
              if (si && context.mounted) {
                await ejecutar(context, () => ref.read(puestosRepositoryProvider).liberar(r.id),
                    exito: 'Reserva de sala cancelada.');
              }
            },
          ),
        ],
      ],
    );
  }
}

String _textoMiembro(MiembroGrupo m) {
  if (m.estado == EstadoMiembro.llegado) {
    return '${m.organizador ? 'Organizador · ' : ''}llegó ${m.llegada == null ? '' : hhmm(m.llegada!)}';
  }
  if (m.organizador) return 'Organizador · sin llegar';
  return m.estado == EstadoMiembro.aceptado ? 'Invitación aceptada · sin llegar' : 'Invitado · sin responder';
}
