import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// Detalle del material y del préstamo (mockup 8, CU-20 a CU-22).
class MaterialDetalleScreen extends ConsumerWidget {
  const MaterialDetalleScreen({super.key, required this.recursoId});

  final String recursoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(catalogoProvider).valueOrNull;
    MaterialVista? m;
    for (final x in lista ?? const <MaterialVista>[]) {
      if (x.recurso.id == recursoId) m = x;
    }
    final ajustes = ref.watch(ajustesActualesProvider);
    final necesitaCuentaAtras = m?.miPrestamo != null &&
        (m!.miPrestamo!.estado == EstadoPrestamo.reservado || m.miPrestamo!.estado == EstadoPrestamo.activo);
    final ahora = necesitaCuentaAtras
        ? (ref.watch(ticProvider).valueOrNull ?? DateTime.now())
        : (ref.watch(ticMinutoProvider).valueOrNull ?? DateTime.now());
    final repo = ref.read(materialRepositoryProvider);

    if (m == null) {
      return Scaffold(
        appBar: const BarraPuesto(titulo: 'Material'),
        body: lista == null
            ? const Center(child: CircularProgressIndicator())
            : const Vacio(icono: Icons.inventory_2_outlined, texto: 'Este material ya no está en el catálogo.'),
      );
    }
    final vista = m;
    final p = vista.miPrestamo;

    Widget accion() {
      if (p != null && p.estado == EstadoPrestamo.reservado) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CajaInfo(
              texto: 'Reservado para ti. Recógelo en el mostrador antes de las ${hhmm(p.recogerAntes!)} '
                  '(${cuentaAtras(p.recogerAntes!.difference(ahora))}) tocando su etiqueta.',
              icono: Icons.schedule,
              color: AppColors.ambarAviso,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.push('/escanear'),
              icon: const Icon(Icons.contactless_outlined),
              label: const Text('Retirar (tocar etiqueta)'),
            ),
            const SizedBox(height: 10),
            BotonPeligro(
              texto: 'Cancelar reserva',
              onPressed: () => ejecutar(context, () => repo.cancelarReservaMaterial(p.id), exito: 'Reserva cancelada.'),
            ),
          ],
        );
      }
      if (p != null && p.estado == EstadoPrestamo.activo) {
        final retrasado = p.retrasado(ahora);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CajaInfo(
              texto: retrasado
                  ? 'El plazo venció a las ${hhmm(p.plazo!)}. Devuélvelo cuanto antes: el retraso suma un strike.'
                  : 'Préstamo activo. Devuélvelo antes de las ${hhmm(p.plazo!)} (${cuentaAtras(p.plazo!.difference(ahora))}).',
              icono: retrasado ? Icons.warning_amber_rounded : Icons.timer_outlined,
              color: retrasado ? AppColors.rojoOcupado : AppColors.azulTinta,
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.push('/escanear'),
              icon: const Icon(Icons.contactless_outlined),
              label: const Text('Devolver (tocar etiqueta en el mostrador)'),
            ),
          ],
        );
      }
      if (p != null && p.estado == EstadoPrestamo.pendienteRevision) {
        return const CajaInfo(
          texto: 'Devolución registrada. El personal está revisando el material.',
          icono: Icons.fact_check_outlined,
        );
      }
      return FilledButton(
        onPressed: vista.estado == EstadoMaterial.disponible
            ? () => ejecutar(context, () => repo.reservarMaterial(vista.recurso.id),
                exito: 'Reservado ${ajustes.reservaMaterial.inMinutes} min. Pasa por el mostrador.')
            : null,
        child: Text(vista.estado == EstadoMaterial.disponible ? 'Reservar este material' : 'No disponible ahora'),
      );
    }

    return Scaffold(
      appBar: BarraPuesto(titulo: vista.recurso.nombre, subtitulo: vista.recurso.codigo),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          Tarjeta(
            padding: const EdgeInsets.symmetric(vertical: 26, horizontal: 16),
            child: Column(
              children: [
                Icon(iconoCategoria(vista.recurso.categoria), size: 56, color: AppColors.azulTinta),
                const SizedBox(height: 12),
                chipMaterial(vista.estado),
                const SizedBox(height: 8),
                Text(
                  'Préstamo máximo ${duracionTexto(ajustes.plazoPrestamo)} · ${vista.recurso.planta}',
                  style: const TextStyle(color: AppColors.grisPizarra, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Tarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Cómo funciona', style: TextStyle(fontWeight: FontWeight.w700)),
                SizedBox(height: 10),
                _Paso(color: AppColors.ambarAviso, titulo: '1. Reservar', texto: 'Lo guardamos para ti mientras vas al mostrador.'),
                _Paso(color: AppColors.verdeCampus, titulo: '2. Retirar', texto: 'Toca su etiqueta en el mostrador.'),
                _Paso(color: AppColors.azulTinta, titulo: '3. Devolver', texto: 'Toca la etiqueta; el personal revisa su estado.'),
              ],
            ),
          ),
          const SizedBox(height: 12),
          CajaInfo(
            texto: 'Te avisamos ${ajustes.avisoAntes.inMinutes > 0 ? '${ajustes.avisoAntes.inMinutes} min' : 'unos segundos'} '
                'antes del plazo. Un retraso suma un strike.',
            icono: Icons.notifications_none,
            color: AppColors.ambarAviso,
          ),
          const SizedBox(height: 20),
          accion(),
        ],
      ),
    );
  }
}

class _Paso extends StatelessWidget {
  const _Paso({required this.color, required this.titulo, required this.texto});

  final Color color;
  final String titulo;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: CircleAvatar(radius: 5, backgroundColor: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(titulo, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(texto, style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
