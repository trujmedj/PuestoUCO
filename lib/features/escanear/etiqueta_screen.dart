import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../domain/toque_inteligente.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';
import '../puestos/reservar_puesto_sheet.dart';

/// Pantalla tras leer una etiqueta: toque inteligente (mockup 5). Es también
/// el destino de los App Links `https://<host>/r/?t=<token>`.
class EtiquetaScreen extends ConsumerStatefulWidget {
  const EtiquetaScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<EtiquetaScreen> createState() => _EtiquetaScreenState();
}

class _EtiquetaScreenState extends ConsumerState<EtiquetaScreen> {
  late Future<ContextoEtiqueta> _contexto;
  bool _ocupado = false;

  @override
  void initState() {
    super.initState();
    _cargar();
    HapticFeedback.mediumImpact();
  }

  void _cargar() {
    _contexto = ref.read(etiquetasRepositoryProvider).contextoEtiqueta(widget.token);
  }

  void _recargar() => setState(_cargar);

  void _cerrar() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/inicio');
    }
  }

  Future<void> _ejecutarAccion(AccionEtiqueta accion, ContextoEtiqueta c) async {
    final puestos = ref.read(puestosRepositoryProvider);
    final salas = ref.read(salasRepositoryProvider);
    final material = ref.read(materialRepositoryProvider);
    final ajustes = ref.read(ajustesActualesProvider);
    final router = GoRouter.of(context);

    Future<void> correr(Future<void> Function() f, String exito, {String? ir}) async {
      setState(() => _ocupado = true);
      final ok = await ejecutar(context, f, exito: exito);
      if (!mounted) return;
      setState(() => _ocupado = false);
      if (ok) {
        HapticFeedback.lightImpact();
        if (ir != null) {
          router.go(ir);
        } else {
          _recargar();
        }
      }
    }

    switch (accion) {
      case AccionEtiqueta.reservarAhora: {
        if (c is ContextoRecurso) {
          await mostrarReservarPuesto(context, c.recurso, ahora: true);
          if (mounted) _recargar();
        }
      }
      case AccionEtiqueta.checkIn: {
        final r = (c as ContextoRecurso).miReservaAqui!;
        await correr(() => puestos.hacerCheckIn(r.id), 'Check-in hecho. ¡A estudiar!', ir: '/reservas');
      }
      case AccionEtiqueta.pausar: {
        final r = (c as ContextoRecurso).miReservaAqui!;
        await correr(() => puestos.pausar(r.id), 'Puesto pausado ${ajustes.duracionPausa.inMinutes} min.',
            ir: '/reservas');
      }
      case AccionEtiqueta.reanudar: {
        final r = (c as ContextoRecurso).miReservaAqui!;
        await correr(() => puestos.reanudar(r.id), 'Bienvenido de vuelta. Puesto reanudado.', ir: '/reservas');
      }
      case AccionEtiqueta.liberar:
      case AccionEtiqueta.cancelarReserva: {
        final r = (c as ContextoRecurso).miReservaAqui!;
        final si = await confirmar(context,
            titulo: accion == AccionEtiqueta.liberar ? '¿Liberar el puesto?' : '¿Cancelar la reserva?',
            texto: 'El puesto quedará libre para otras personas.',
            si: accion == AccionEtiqueta.liberar ? 'Me voy' : 'Cancelar reserva',
            peligroso: true);
        if (si) await correr(() => puestos.liberar(r.id), 'Puesto liberado.');
      }
      case AccionEtiqueta.confirmarLlegadaSala: {
        final s = (c as ContextoRecurso).miSalaAqui!;
        await correr(() => salas.confirmarLlegada(s.reserva.id), 'Llegada confirmada.',
            ir: '/inicio/salas/${s.sala.id}');
      }
      case AccionEtiqueta.retirarMaterial: {
        final rc = c as ContextoRecurso;
        final si = await confirmar(context,
            titulo: 'Retirar ${rc.recurso.nombre}',
            texto: 'Plazo de devolución: ${duracionTexto(ajustes.plazoPrestamo)}. '
                'Te avisaremos ${ajustes.avisoAntes.inMinutes > 0 ? '${ajustes.avisoAntes.inMinutes} min' : 'poco'} antes. '
                'Un retraso suma un strike.',
            si: 'Acepto');
        if (si) await correr(() => material.retirarMaterial(rc.recurso.id), 'Préstamo registrado.', ir: '/reservas');
      }
      case AccionEtiqueta.devolverMaterial: {
        final rc = c as ContextoRecurso;
        await correr(() => material.devolverMaterial(rc.recurso.id),
            'Devolución registrada. El personal revisará el material.');
      }
      case AccionEtiqueta.reportarIncidencia: {
        final rc = c as ContextoRecurso;
        router.push('/incidencia/${rc.recurso.id}');
      }
      case AccionEtiqueta.avisarDueno: {
        router.pushReplacement('/ficha?t=${c.token}');
      }
      case AccionEtiqueta.verMisObjetos: {
        router.go('/inicio/objetos');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ajustes = ref.watch(ajustesActualesProvider);
    final ahora = ref.watch(ticMinutoProvider).valueOrNull ?? DateTime.now();
    return FutureBuilder<ContextoEtiqueta>(
      future: _contexto,
      builder: (context, snap) {
        final c = snap.data;
        return Scaffold(
          appBar: BarraPuesto(
            titulo: 'Etiqueta leída',
            subtitulo: c == null ? 'Comprobando…' : _subtitulo(c),
            acciones: [IconButton(onPressed: _cerrar, icon: const Icon(Icons.close), tooltip: 'Cerrar')],
          ),
          body: () {
            if (snap.hasError) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const SizedBox(height: 40),
                    const Icon(Icons.error_outline, size: 56, color: AppColors.rojoOcupado),
                    const SizedBox(height: 12),
                    const Text('Etiqueta no válida',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 8),
                    Text(snap.error.toString(), textAlign: TextAlign.center),
                    const SizedBox(height: 24),
                    FilledButton(onPressed: () => context.pushReplacement('/escanear'), child: const Text('Escanear otra')),
                  ],
                ),
              );
            }
            if (c == null) return const Center(child: CircularProgressIndicator());
            final d = decidirToque(c, ahora, ajustes);
            return _cuerpo(c, d, ajustes.enRedUniversidad);
          }(),
        );
      },
    );
  }

  String _subtitulo(ContextoEtiqueta c) => switch (c) {
        ContextoRecurso(:final recurso) => [recurso.nombre, recurso.planta].where((s) => s.isNotEmpty).join(' · '),
        ContextoObjeto(:final ficha) => ficha.nombre,
      };

  Widget _cuerpo(ContextoEtiqueta c, DecisionToque d, bool enRed) {
    final (IconData icono, String nombre, String detalle) = switch (c) {
      ContextoRecurso(:final recurso) => (
          recurso.tipo == TipoRecurso.puesto
              ? Icons.chair_alt_outlined
              : recurso.tipo == TipoRecurso.sala
                  ? Icons.groups_outlined
                  : iconoCategoria(recurso.categoria),
          recurso.nombre,
          [
            textoCaracteristicas(recurso.caracteristicas),
            if (recurso.zona.isNotEmpty) 'Zona ${recurso.zona}',
            if (recurso.tipo == TipoRecurso.material) recurso.codigo,
          ].where((s) => s.isNotEmpty).join(' · '),
        ),
      ContextoObjeto(:final ficha) => (iconoCategoria(ficha.categoria), ficha.nombre, 'Objeto personal'),
    };
    final colorChip = switch (d.estadoTexto) {
      'Libre' || 'Disponible' || 'Tuyo' => AppColors.verdeCampus,
      'Ocupado' || 'Retrasado' || 'Objeto perdido' || 'Perdido' => AppColors.rojoOcupado,
      'Bloqueado' || 'Mantenimiento' => AppColors.grisPizarra,
      'Pausado' || 'Pausado por ti' || 'Prestado' || 'Prestado a ti' => AppColors.azulTinta,
      _ => AppColors.ambarAviso,
    };
    final incidencias = c is ContextoRecurso ? c.incidenciasAbiertas : 0;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Tarjeta(
          padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
          child: Column(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: AppColors.verdeCampus.withAlpha(36),
                child: Icon(icono, size: 32, color: AppColors.verdeCampus),
              ),
              const SizedBox(height: 10),
              Text(nombre, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.azulTinta)),
              if (detalle.isNotEmpty)
                Text(detalle, style: const TextStyle(color: AppColors.grisPizarra, fontSize: 13)),
              const SizedBox(height: 10),
              ChipEstado(texto: d.estadoTexto, color: colorChip, icono: Icons.circle_outlined),
            ],
          ),
        ),
        const SizedBox(height: 12),
        CajaInfo(
          texto: '${d.sugerida != null ? 'Toque inteligente: ' : ''}${d.explicacion}',
          icono: Icons.auto_awesome_outlined,
          color: AppColors.verdeCampus,
        ),
        if (incidencias > 0) ...[
          const SizedBox(height: 8),
          CajaInfo(
            texto: 'Hay $incidencias incidencia(s) abierta(s) en este recurso.',
            icono: Icons.warning_amber_rounded,
            color: AppColors.ambarAviso,
          ),
        ],
        const SizedBox(height: 24),
        if (d.sugerida != null)
          FilledButton.icon(
            onPressed: _ocupado ? null : () => _ejecutarAccion(d.sugerida!, c),
            icon: Icon(_iconoAccion(d.sugerida!)),
            label: Text(d.sugerida!.etiqueta),
          ),
        for (final a in d.otras) ...[
          const SizedBox(height: 10),
          a == AccionEtiqueta.liberar || a == AccionEtiqueta.cancelarReserva
              ? BotonPeligro(
                  texto: a.etiqueta,
                  icono: _iconoAccion(a),
                  onPressed: _ocupado ? null : () => _ejecutarAccion(a, c),
                )
              : OutlinedButton.icon(
                  onPressed: _ocupado ? null : () => _ejecutarAccion(a, c),
                  icon: Icon(_iconoAccion(a)),
                  label: Text(a.etiqueta),
                ),
        ],
        const SizedBox(height: 16),
        if (c is ContextoRecurso)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(enRed ? Icons.verified_user_outlined : Icons.wifi_off,
                  size: 16, color: enRed ? AppColors.verdeCampus : AppColors.rojoOcupado),
              const SizedBox(width: 6),
              Text(
                enRed ? 'Verificado: sesión activa · red de la universidad' : 'Fuera de la red de la universidad',
                style: TextStyle(fontSize: 12, color: enRed ? AppColors.grisPizarra : AppColors.rojoOcupado),
              ),
            ],
          ),
      ],
    );
  }
}

IconData _iconoAccion(AccionEtiqueta a) => switch (a) {
      AccionEtiqueta.reservarAhora => Icons.event_seat_outlined,
      AccionEtiqueta.checkIn => Icons.check_circle_outline,
      AccionEtiqueta.pausar => Icons.pause_circle_outline,
      AccionEtiqueta.reanudar => Icons.play_circle_outline,
      AccionEtiqueta.liberar => Icons.logout,
      AccionEtiqueta.cancelarReserva => Icons.cancel_outlined,
      AccionEtiqueta.confirmarLlegadaSala => Icons.how_to_reg_outlined,
      AccionEtiqueta.retirarMaterial => Icons.shopping_bag_outlined,
      AccionEtiqueta.devolverMaterial => Icons.assignment_return_outlined,
      AccionEtiqueta.reportarIncidencia => Icons.report_problem_outlined,
      AccionEtiqueta.avisarDueno => Icons.notifications_active_outlined,
      AccionEtiqueta.verMisObjetos => Icons.sell_outlined,
    };
