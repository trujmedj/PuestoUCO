import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// CU-33 ReportarIncidenciaPuesto (mockup 6): tipo, ¿se puede usar? y foto.
class IncidenciaScreen extends ConsumerStatefulWidget {
  const IncidenciaScreen({super.key, required this.recursoId});

  final String recursoId;

  @override
  ConsumerState<IncidenciaScreen> createState() => _IncidenciaScreenState();
}

class _IncidenciaScreenState extends ConsumerState<IncidenciaScreen> {
  TipoIncidencia _tipo = TipoIncidencia.enchufe;
  bool _utilizable = true;
  String? _foto;
  bool _enviando = false;
  final _descripcion = TextEditingController();
  late final Future<List<Incidencia>> _abiertas =
      ref.read(incidenciasRepositoryProvider).incidenciasAbiertas(widget.recursoId);

  static const _tipos = [
    TipoIncidencia.enchufe,
    TipoIncidencia.silla,
    TipoIncidencia.mesa,
    TipoIncidencia.luz,
    TipoIncidencia.limpieza,
    TipoIncidencia.otro,
  ];

  @override
  void dispose() {
    _descripcion.dispose();
    super.dispose();
  }

  Future<void> _elegirFoto() async {
    try {
      final foto = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 65, maxWidth: 1280);
      if (foto != null && mounted) setState(() => _foto = foto.path);
    } catch (_) {
      if (mounted) mostrarMensaje(context, 'No se pudo abrir la cámara.', error: true);
    }
  }

  Future<void> _enviar() async {
    setState(() => _enviando = true);
    try {
      final r = await ref.read(incidenciasRepositoryProvider).reportarIncidencia(
            recursoId: widget.recursoId,
            tipo: _tipo,
            utilizable: _utilizable,
            descripcion: _descripcion.text,
            fotoPath: _foto,
          );
      if (!mounted) return;
      mostrarMensaje(
        context,
        r.nueva
            ? 'Incidencia enviada. El personal ya está avisado.'
            : 'Ya había un aviso igual: se ha sumado tu confirmación (${r.confirmaciones}).',
      );
      context.pop();
    } catch (e) {
      if (mounted) mostrarMensaje(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final recurso = ref.watch(recursoProvider(widget.recursoId)).valueOrNull;
    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Reportar incidencia',
        subtitulo: recurso == null ? null : '${recurso.nombre} · ${recurso.planta}',
        acciones: [IconButton(onPressed: () => context.pop(), icon: const Icon(Icons.close), tooltip: 'Cerrar')],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('¿Qué ocurre?', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.azulTinta)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final t in _tipos)
                ChoiceChip(
                  avatar: Icon(iconoIncidencia(t), size: 16),
                  label: Text(etiquetaIncidencia(t)),
                  selected: _tipo == t,
                  selectedColor: AppColors.verdeCampus.withAlpha(60),
                  onSelected: (_) => setState(() => _tipo = t),
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Text('¿Se puede usar el puesto?', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.azulTinta)),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Sí, se puede usar')),
              ButtonSegment(value: false, label: Text('No se puede usar')),
            ],
            selected: {_utilizable},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _utilizable = s.first),
          ),
          const SizedBox(height: 18),
          const Text('Descripción (opcional)', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.azulTinta)),
          const SizedBox(height: 8),
          TextField(
            controller: _descripcion,
            maxLines: 3,
            maxLength: 300,
            decoration: const InputDecoration(hintText: 'El enchufe de la mesa no da corriente.'),
          ),
          const SizedBox(height: 8),
          Tarjeta(
            onTap: _elegirFoto,
            child: _foto == null
                ? const Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.photo_camera_outlined, color: AppColors.azulTinta),
                      SizedBox(width: 8),
                      Text('Añadir foto (opcional)', style: TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  )
                : Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.file(File(_foto!), width: 64, height: 64, fit: BoxFit.cover),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('Foto añadida')),
                      IconButton(onPressed: () => setState(() => _foto = null), icon: const Icon(Icons.delete_outline)),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<List<Incidencia>>(
            future: _abiertas,
            builder: (context, snap) {
              final iguales = (snap.data ?? const <Incidencia>[]).where((i) => i.tipo == _tipo).toList();
              if (iguales.isEmpty) return const SizedBox.shrink();
              return CajaInfo(
                texto: 'Ya hay ${iguales.length} aviso igual abierto (${iguales.first.confirmaciones} confirmaciones). '
                    'Se sumará tu confirmación a la misma incidencia.',
                icono: Icons.warning_amber_rounded,
                color: AppColors.ambarAviso,
              );
            },
          ),
          if (!_utilizable) ...[
            const SizedBox(height: 8),
            const CajaInfo(
              texto: 'Se propondrá al personal bloquear el puesto hasta repararlo.',
              icono: Icons.block,
              color: AppColors.grisPizarra,
            ),
          ],
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _enviando ? null : _enviar,
            child: Text(_enviando ? 'Enviando…' : 'Enviar incidencia'),
          ),
        ],
      ),
    );
  }
}
