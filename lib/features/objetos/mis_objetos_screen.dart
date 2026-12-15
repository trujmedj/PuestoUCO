import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../services/nfc_service.dart';
import '../../ui/widgets/comunes.dart';

/// Mis objetos (mockup 9, CU-25 y CU-26) y objetos encontrados por la biblioteca.
class MisObjetosScreen extends ConsumerWidget {
  const MisObjetosScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final objetos = ref.watch(misObjetosProvider);
    final encontrados = ref.watch(encontradosProvider).valueOrNull ?? const [];
    final repo = ref.read(objetosRepositoryProvider);
    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Mis objetos',
        subtitulo: 'Pegatinas NFC vinculadas',
        acciones: [
          IconButton(
            tooltip: 'Añadir objeto',
            onPressed: () => vincularPegatina(context, ref),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          Asincrono<List<ObjetoPersonal>>(
            valor: objetos,
            builder: (lista) {
              if (lista.isEmpty) {
                return const Vacio(
                    icono: Icons.sell_outlined,
                    texto: 'Registra tus cosas, con o sin pegatina NFC, para que te avisemos si aparecen.');
              }
              final perdidos = lista.where((o) => o.perdido).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final o in lista)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Tarjeta(
                        onTap: () => _acciones(context, ref, o),
                        child: Row(
                          children: [
                            CircleAvatar(
                              backgroundColor: AppColors.azulTinta.withAlpha(26),
                              child: Icon(iconoCategoria(o.categoria), color: AppColors.azulTinta),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(o.nombre, style: const TextStyle(fontWeight: FontWeight.w700)),
                                  Text(o.token.isEmpty ? 'Sin etiqueta' : 'Pegatina vinculada',
                                      style: TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
                                ],
                              ),
                            ),
                            o.perdido
                                ? const ChipEstado(
                                    texto: 'Perdido', color: AppColors.rojoOcupado, icono: Icons.warning_amber_rounded)
                                : const ChipEstado(
                                    texto: 'En mi poder', color: AppColors.verdeCampus, icono: Icons.check_circle_outline),
                          ],
                        ),
                      ),
                    ),
                  for (final o in perdidos)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: AppColors.rojoOcupado.withAlpha(24),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('${o.nombre} marcada como perdida', style: const TextStyle(fontWeight: FontWeight.w700)),
                            const SizedBox(height: 4),
                            Text(
                                o.token.isEmpty
                                    ? 'No tiene etiqueta: te avisaremos si la biblioteca publica un objeto parecido.'
                                    : 'Quien escanee la pegatina verá una ficha mínima y podrá avisarte sin ver tus datos.',
                                style: TextStyle(fontSize: 12.5)),
                            const SizedBox(height: 10),
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: AppColors.azulTinta),
                              onPressed: () =>
                                  ejecutar(context, () => repo.marcarPerdido(o.id, false), exito: '¡Qué bien! Ficha pública desactivada.'),
                              child: const Text('Ya lo he recuperado'),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: () => vincularPegatina(context, ref),
            icon: const Icon(Icons.contactless_outlined),
            label: const Text('Añadir objeto'),
          ),
          const TituloSeccion('Encontrados en la biblioteca'),
          if (encontrados.isEmpty)
            const Vacio(icono: Icons.search, texto: 'Ahora mismo no hay objetos encontrados.')
          else
            Card(
              child: Column(
                children: [
                  for (final e in encontrados)
                    ListTile(
                      leading: Icon(iconoCategoria(e.categoria)),
                      title: Text(e.descripcion),
                      subtitle: Text('${e.lugar} · ${fechaCorta(e.fecha)}'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _acciones(BuildContext context, WidgetRef ref, ObjetoPersonal o) {
    final repo = ref.read(objetosRepositoryProvider);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(o.nombre, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
              subtitle: Text(o.descripcion.isEmpty ? (categoriasObjeto[o.categoria] ?? '') : o.descripcion),
            ),
            if (!o.perdido)
              ListTile(
                leading: const Icon(Icons.warning_amber_rounded, color: AppColors.rojoOcupado),
                title: const Text('Lo he perdido'),
                subtitle: const Text('Activa la ficha pública y busca coincidencias'),
                onTap: () {
                  Navigator.pop(c);
                  ejecutar(context, () => repo.marcarPerdido(o.id, true),
                      exito: 'Marcado como perdido. Te avisaremos si alguien lo encuentra.');
                },
              )
            else
              ListTile(
                leading: const Icon(Icons.check_circle_outline, color: AppColors.verdeCampus),
                title: const Text('Ya lo he recuperado'),
                onTap: () {
                  Navigator.pop(c);
                  ejecutar(context, () => repo.marcarPerdido(o.id, false), exito: 'Ficha pública desactivada.');
                },
              ),
            if (o.token.isNotEmpty)
              ListTile(
              leading: const Icon(Icons.public),
              title: const Text('Ver ficha pública'),
              subtitle: const Text('Lo que ve quien escanea la pegatina'),
              onTap: () {
                final router = GoRouter.of(context);
                Navigator.pop(c);
                router.push('/ficha?t=${o.token}');
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// CU-25: datos del objeto y grabación de la URL pública en la pegatina.
Future<void> vincularPegatina(BuildContext context, WidgetRef ref) async {
  final nombre = TextEditingController();
  final descripcion = TextEditingController();
  var categoria = 'mochila';
  var conPegatina = false;
  final datos = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: const Text('Añadir objeto'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nombre, decoration: const InputDecoration(labelText: 'Nombre (p. ej. Mochila azul)')),
              const SizedBox(height: 10),
              TextField(controller: descripcion, decoration: const InputDecoration(labelText: 'Descripción (opcional)')),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  for (final e in categoriasObjeto.entries)
                    ChoiceChip(
                      avatar: Icon(iconoCategoria(e.key), size: 16),
                      label: Text(e.value),
                      selected: categoria == e.key,
                      onSelected: (_) => setState(() => categoria = e.key),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, icon: Icon(Icons.label_off_outlined), label: Text('Sin etiqueta')),
                  ButtonSegment(value: true, icon: Icon(Icons.contactless_outlined), label: Text('Pegatina NFC')),
                ],
                selected: {conPegatina},
                showSelectedIcon: false,
                onSelectionChanged: (v) => setState(() => conPegatina = v.first),
              ),
              const SizedBox(height: 8),
              Text(
                conPegatina
                    ? 'Grabarás una pegatina NFC: quien la escanee podrá avisarte sin ver tus datos.'
                    : 'Sin etiqueta: si lo pierdes, te avisaremos cuando la biblioteca publique algo parecido.',
                style: const TextStyle(fontSize: 12.5),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true), child: Text(conPegatina ? 'Siguiente' : 'Guardar')),
        ],
      ),
    ),
  );
  // Los controladores no se liberan aquí: el diálogo aún los usa durante la
  // animación de cierre. El recolector se encarga de ellos.
  final textoNombre = nombre.text;
  final textoDescripcion = descripcion.text;
  if (datos != true || !context.mounted) return;
  if (textoNombre.trim().isEmpty) {
    mostrarMensaje(context, 'Indica un nombre para el objeto.', error: true);
    return;
  }

  final repo = ref.read(objetosRepositoryProvider);
  String? token;
  if (conPegatina) {
    token = repo.nuevoTokenObjeto();
    final grabada = await grabarEtiqueta(context, ref, AppConfig.urlEtiqueta(token));
    if (!grabada || !context.mounted) return;
  }
  await ejecutar(
    context,
    () => repo.registrarObjeto(nombre: textoNombre, categoria: categoria, token: token, descripcion: textoDescripcion),
    exito: conPegatina ? 'Objeto registrado con su pegatina.' : 'Objeto registrado sin etiqueta.',
  );
}

/// Diálogo «Acerca la pegatina» que graba [url] por NFC. En el emulador o sin
/// NFC permite simular la grabación. Devuelve true si se grabó.
Future<bool> grabarEtiqueta(BuildContext context, WidgetRef ref, String url) async {
  final nfc = ref.read(nfcServiceProvider);
  final hayNfc = await nfc.disponible();
  if (!context.mounted) return false;
  final demo = ref.read(ajustesActualesProvider).modoDemo;
  final simulable = !hayNfc || kDebugMode || demo;

  final resultado = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (c) => _DialogoGrabar(nfc: nfc, url: url, hayNfc: hayNfc, simulable: simulable),
  );
  return resultado ?? false;
}

class _DialogoGrabar extends StatefulWidget {
  const _DialogoGrabar({required this.nfc, required this.url, required this.hayNfc, required this.simulable});

  final NfcService nfc;
  final String url;
  final bool hayNfc;
  final bool simulable;

  @override
  State<_DialogoGrabar> createState() => _DialogoGrabarState();
}

class _DialogoGrabarState extends State<_DialogoGrabar> {
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.hayNfc) _grabar();
  }

  Future<void> _grabar() async {
    try {
      await widget.nfc.grabarUrl(widget.url);
      if (mounted) Navigator.pop(context, true);
    } on NfcError catch (e) {
      if (mounted) setState(() => _error = e.mensaje);
    } catch (_) {
      if (mounted) setState(() => _error = 'No se pudo grabar la pegatina.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Acerca la pegatina'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.contactless_outlined, size: 56, color: AppColors.verdeCampus),
          const SizedBox(height: 10),
          Text(widget.hayNfc
              ? 'Mantén el móvil sobre la pegatina NFC hasta que se grabe.'
              : 'Este dispositivo no tiene NFC.'),
          if (_error != null) ...[
            const SizedBox(height: 10),
            CajaInfo(texto: _error!, icono: Icons.error_outline, color: AppColors.rojoOcupado),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            widget.nfc.cancelar();
            Navigator.pop(context, false);
          },
          child: const Text('Cancelar'),
        ),
        if (_error != null && widget.hayNfc)
          TextButton(
            onPressed: () {
              setState(() => _error = null);
              _grabar();
            },
            child: const Text('Reintentar'),
          ),
        if (widget.simulable)
          FilledButton(
            onPressed: () {
              widget.nfc.cancelar();
              Navigator.pop(context, true);
            },
            child: const Text('Simular grabación'),
          ),
      ],
    );
  }
}
