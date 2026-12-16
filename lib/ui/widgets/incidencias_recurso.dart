import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import 'comunes.dart';

/// Detalle de las incidencias abiertas de un recurso (RF-13, CU-33): qué
/// ocurre, si se puede usar, cuántos avisos tiene y desde cuándo. Lo ven tanto
/// los estudiantes como el personal; nunca muestra quién la reportó.
class IncidenciasRecurso extends ConsumerWidget {
  const IncidenciasRecurso({super.key, required this.recursoId, this.total});

  final String recursoId;

  /// Número de incidencias ya conocido (para el texto mientras carga).
  final int? total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final incidencias = ref.watch(incidenciasRecursoProvider(recursoId));
    final esPersonal = ref.watch(sesionProvider).valueOrNull?.esPersonal ?? false;
    return incidencias.when(
      loading: () => CajaInfo(
        texto: total == null ? 'Cargando incidencias…' : 'Cargando $total incidencia(s) abierta(s)…',
        icono: Icons.warning_amber_rounded,
        color: AppColors.ambarAviso,
      ),
      error: (_, __) => CajaInfo(
        texto: total == null
            ? 'No se han podido cargar las incidencias de este recurso.'
            : 'Tiene $total incidencia(s) abierta(s), pero no se ha podido cargar el detalle.',
        icono: Icons.warning_amber_rounded,
        color: AppColors.ambarAviso,
      ),
      data: (lista) {
        if (lista.isEmpty) return const SizedBox.shrink();
        final ordenadas = [...lista]..sort((a, b) => b.apertura.compareTo(a.apertura));
        return Container(
          decoration: BoxDecoration(
            color: AppColors.ambarAviso.withAlpha(28),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.ambarAviso.withAlpha(120)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.ambarTexto),
                  const SizedBox(width: 6),
                  Text(
                    ordenadas.length == 1 ? '1 incidencia abierta' : '${ordenadas.length} incidencias abiertas',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ambarTexto),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final i in ordenadas) _FilaDetalle(incidencia: i, conFoto: esPersonal),
            ],
          ),
        );
      },
    );
  }
}

class _FilaDetalle extends ConsumerWidget {
  const _FilaDetalle({required this.incidencia, required this.conFoto});

  final Incidencia incidencia;

  /// Las fotos solo las puede abrir el personal (política de Storage).
  final bool conFoto;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = incidencia;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(iconoIncidencia(i.tipo), size: 20, color: AppColors.ambarTexto),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(etiquetaIncidencia(i.tipo), style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  '${i.utilizable ? 'Se puede usar' : 'No se puede usar'} · '
                  '${i.confirmaciones} aviso${i.confirmaciones == 1 ? '' : 's'} · ${fechaHora(i.apertura)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra),
                ),
                if (i.descripcion.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(i.descripcion, style: const TextStyle(fontSize: 13.5)),
                  ),
                if (conFoto && i.fotoPath != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => verFotoIncidencia(context, ref, i.fotoPath!),
                      icon: const Icon(Icons.photo_outlined, size: 16),
                      label: const Text('Ver foto adjunta'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Abre la foto adjunta de una incidencia en un diálogo.
Future<void> verFotoIncidencia(BuildContext context, WidgetRef ref, String fotoPath) async {
  final url = await ref.read(incidenciasRepositoryProvider).urlFoto(fotoPath);
  if (!context.mounted) return;
  if (url == null) {
    mostrarMensaje(context, 'No se pudo cargar la foto de la incidencia.', error: true);
    return;
  }
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Foto de la incidencia'),
      content: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: url.startsWith('http')
            ? Image.network(
                url,
                fit: BoxFit.contain,
                loadingBuilder: (_, child, progreso) => progreso == null
                    ? child
                    : const SizedBox(height: 180, child: Center(child: CircularProgressIndicator())),
                errorBuilder: (_, __, ___) => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.broken_image_outlined, size: 40, color: AppColors.grisPizarra),
                      SizedBox(height: 8),
                      Text('No se pudo mostrar la imagen.'),
                    ],
                  ),
                ),
              )
            : Image.file(File(url), fit: BoxFit.contain),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cerrar'))],
    ),
  );
}
