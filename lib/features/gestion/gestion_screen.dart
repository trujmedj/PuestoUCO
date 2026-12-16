import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/errores.dart';
import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';
import '../objetos/mis_objetos_screen.dart' show grabarEtiqueta;
import 'bloquear_dialogo.dart';
import 'etiqueta_recurso.dart';

/// Gestión del personal (mockup 11): resumen y KPI, puestos, incidencias,
/// inventario y objetos encontrados.
class GestionScreen extends StatelessWidget {
  const GestionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: const BarraPuesto(
          titulo: 'Gestión',
          subtitulo: 'Personal de biblioteca',
          abajo: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: AppColors.ambarAviso,
            tabs: [
              Tab(text: 'Resumen'),
              Tab(text: 'Puestos'),
              Tab(text: 'Incidencias'),
              Tab(text: 'Inventario'),
              Tab(text: 'Encontrados'),
            ],
          ),
        ),
        body: const TabBarView(
          children: [_Resumen(), _Puestos(), _Incidencias(), _Inventario(), _Encontrados()],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Resumen: CU-13 ConsultarOcupacion y KPI (apartado 1.3.3)
// ---------------------------------------------------------------------------
class _Resumen extends ConsumerWidget {
  const _Resumen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resumen = ref.watch(resumenOcupacionProvider);
    final incidenciasAsync = ref.watch(incidenciasAbiertasProvider);
    final incidencias = incidenciasAsync.valueOrNull ?? const <IncidenciaVista>[];
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(resumenOcupacionProvider);
        ref.invalidate(incidenciasAbiertasProvider);
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          const TarjetaHorario(),
          const SizedBox(height: 12),
          // Los KPI y las incidencias se cargan por separado: si una consulta
          // falla, la otra se sigue viendo.
          ...resumen.when(
            data: _indicadores,
            loading: () => const [
              Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            ],
            error: (e, _) => [
              _ErrorCarga(
                titulo: 'No se han podido cargar los indicadores.',
                error: e,
                onReintentar: () => ref.invalidate(resumenOcupacionProvider),
              ),
            ],
          ),
          TituloSeccion('Incidencias abiertas',
              accion: ChipEstado(
                  texto: '${incidencias.length}', color: AppColors.ambarAviso, icono: Icons.warning_amber_rounded)),
          incidenciasAsync.when(
            data: (lista) => lista.isEmpty
                ? const Vacio(icono: Icons.check_circle_outline, texto: 'No hay incidencias abiertas.')
                : Column(children: [for (final i in lista.take(3)) _FilaIncidencia(vista: i)]),
            loading: () =>
                const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
            error: (e, _) => _ErrorCarga(
              titulo: 'No se han podido cargar las incidencias.',
              error: e,
              onReintentar: () => ref.invalidate(incidenciasAbiertasProvider),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => DefaultTabController.of(context).animateTo(1),
                  icon: const Icon(Icons.block),
                  label: const Text('Bloquear puesto'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => DefaultTabController.of(context).animateTo(4),
                  icon: const Icon(Icons.search),
                  label: const Text('Objetos hallados'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _indicadores(ResumenOcupacion r) => [
        if (r.reservasAnalizadas == 0)
          const CajaInfo(texto: 'Sin datos del periodo.', icono: Icons.info_outline)
        else ...[
          Row(
            children: [
              Expanded(child: _Kpi(titulo: 'Ocupación efectiva', valor: porcentaje(r.ocupacionEfectiva), detalle: '7 días')),
              const SizedBox(width: 10),
              Expanded(
                child: _Kpi(
                  titulo: 'Tasa de no-show',
                  valor: porcentaje(r.tasaNoShow),
                  detalle: 'objetivo ≤ 10 %',
                  alerta: r.tasaNoShow > 0.10,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _Kpi(
                  titulo: 'Conversión',
                  valor: porcentaje(r.conversion),
                  detalle: 'objetivo ≥ 85 %',
                  alerta: r.conversion < 0.85,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: _Kpi(titulo: 'Abandono de pausas', valor: porcentaje(r.abandonoPausas), detalle: '14 días')),
            ],
          ),
        ],
        const TituloSeccion('Ocupación por zona (ahora)'),
        Tarjeta(
          child: Column(
            children: [
              for (final e in (r.ocupacionActualPorZona.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
                _Barra(etiqueta: 'Zona ${e.key}', valor: e.value.clamp(0.0, 1.0)),
            ],
          ),
        ),
        const TituloSeccion('Ocupación media por franja (7 días)'),
        Tarjeta(
          child: SizedBox(
            height: 120,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final e in r.ocupacionPorFranja.entries)
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          height: 90 * e.value.clamp(0.0, 1.0) + 2,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          decoration: BoxDecoration(
                            color: e.value > 0.75 ? AppColors.rojoOcupado : AppColors.verdeCampus,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text('${e.key}', style: const TextStyle(fontSize: 9, color: AppColors.grisPizarra)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ];
}

/// Error de carga con el detalle técnico y un botón para reintentar, para que
/// un fallo no deje la pestaña en blanco ni oculte su causa.
class _ErrorCarga extends StatelessWidget {
  const _ErrorCarga({required this.titulo, required this.error, required this.onReintentar});

  final String titulo;
  final Object error;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) {
    final detalle = error is AppException ? (error as AppException).mensaje : error.toString();
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline, color: AppColors.rojoOcupado),
              const SizedBox(width: 8),
              Expanded(child: Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700))),
            ],
          ),
          const SizedBox(height: 6),
          Text(detalle, maxLines: 6, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: onReintentar,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Reintentar'),
            ),
          ),
        ],
      ),
    );
  }
}

class _Kpi extends StatelessWidget {
  const _Kpi({required this.titulo, required this.valor, required this.detalle, this.alerta = false});

  final String titulo;
  final String valor;
  final String detalle;
  final bool alerta;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo, style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
          const SizedBox(height: 4),
          Text(valor,
              style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: alerta ? AppColors.ambarTexto : AppColors.verdeCampus)),
          Text(detalle, style: const TextStyle(fontSize: 11, color: AppColors.grisPizarra)),
        ],
      ),
    );
  }
}

class _Barra extends StatelessWidget {
  const _Barra({required this.etiqueta, required this.valor});

  final String etiqueta;
  final double valor;

  @override
  Widget build(BuildContext context) {
    final color = valor > 0.75 ? AppColors.rojoOcupado : (valor > 0.5 ? AppColors.ambarAviso : AppColors.verdeCampus);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(width: 60, child: Text(etiqueta, style: const TextStyle(fontSize: 13))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  value: valor, minHeight: 10, color: color, backgroundColor: AppColors.grisPapel),
            ),
          ),
          SizedBox(width: 48, child: Text(porcentaje(valor), textAlign: TextAlign.right)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Puestos: CU-12 BloquearPuesto
// ---------------------------------------------------------------------------
class _Puestos extends ConsumerStatefulWidget {
  const _Puestos();

  @override
  ConsumerState<_Puestos> createState() => _PuestosState();
}

class _PuestosState extends ConsumerState<_Puestos> {
  static const _salas = 'Salas';
  String _zona = 'B';

  @override
  Widget build(BuildContext context) {
    final zonas = ref.watch(zonasProvider).valueOrNull ?? const ['A', 'B', 'C'];
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<String>(
                  segments: [
                    for (final z in zonas) ButtonSegment(value: z, label: Text('Zona $z')),
                    const ButtonSegment(value: _salas, label: Text('Salas')),
                  ],
                  selected: {_zona},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _zona = s.first),
                ),
                const SizedBox(height: 8),
                const CajaInfo(
                  texto: 'Desde el menú de cada recurso puedes bloquearlo o grabar su etiqueta NFC.',
                  icono: Icons.contactless_outlined,
                ),
              ],
            ),
          ),
        ),
        if (_zona == _salas)
          ...ref.watch(salasProvider).when(
                loading: () => const [
                  SliverToBoxAdapter(
                    child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
                  ),
                ],
                error: (e, _) => [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    sliver: SliverToBoxAdapter(
                      child: CajaInfo(texto: e.toString(), icono: Icons.error_outline, color: AppColors.rojoOcupado),
                    ),
                  ),
                ],
                data: (lista) => [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    sliver: SliverList.builder(
                      itemCount: lista.length,
                      itemBuilder: (context, i) {
                        final s = lista[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: _filaRecurso(context, s.sala, s.estado, 0),
                        );
                      },
                    ),
                  ),
                ],
              )
        else
          ...ref.watch(puestosZonaProvider(_zona)).when(
                loading: () => const [
                  SliverToBoxAdapter(
                    child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
                  ),
                ],
                error: (e, _) => [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    sliver: SliverToBoxAdapter(
                      child: CajaInfo(texto: e.toString(), icono: Icons.error_outline, color: AppColors.rojoOcupado),
                    ),
                  ),
                ],
                data: (lista) => [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                    sliver: SliverList.builder(
                      itemCount: lista.length,
                      itemBuilder: (context, i) {
                        final p = lista[i];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: _filaRecurso(context, p.recurso, p.estado, p.incidenciasAbiertas),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ],
    );
  }

  Widget _filaRecurso(BuildContext context, Recurso r, EstadoRecurso estado, int incidencias) {
    final bloqueado = estado == EstadoRecurso.bloqueado;
    return ListTile(
      leading: Icon(iconoEstado(estado), color: colorEstado(estado)),
      title: Row(
        children: [
          Text(r.tipo == TipoRecurso.sala ? r.nombre : r.codigo, style: const TextStyle(fontWeight: FontWeight.w600)),
          if (incidencias > 0) ...[
            const SizedBox(width: 6),
            const Icon(Icons.warning_amber_rounded, size: 16, color: AppColors.ambarTexto),
          ],
        ],
      ),
      subtitle: Text(bloqueado && r.bloqueo != null
          ? 'Bloqueado hasta ${fechaHora(r.bloqueo!.fin)} · ${r.motivoBloqueo ?? ''}'
          : textoEstadoRecurso(estado)),
      trailing: PopupMenuButton<String>(
        useRootNavigator: true,
        onSelected: (v) {
          switch (v) {
            case 'bloquear':
              mostrarBloquearPuesto(context, ref, r);
            case 'desbloquear':
              ejecutar(context, () => ref.read(gestionRepositoryProvider).desbloquearPuesto(r.id),
                  exito: '${r.codigo} desbloqueado.');
            case 'etiqueta':
              grabarEtiquetaRecurso(context, ref, r);
          }
        },
        itemBuilder: (_) => [
          bloqueado
              ? const PopupMenuItem(value: 'desbloquear', child: Text('Desbloquear'))
              : const PopupMenuItem(value: 'bloquear', child: Text('Bloquear')),
          const PopupMenuItem(value: 'etiqueta', child: Text('Grabar etiqueta NFC')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Incidencias: RF-16
// ---------------------------------------------------------------------------
class _Incidencias extends ConsumerWidget {
  const _Incidencias();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(incidenciasAbiertasProvider);
    return Asincrono<List<IncidenciaVista>>(
      valor: lista,
      error: (e) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          _ErrorCarga(
            titulo: 'No se han podido cargar las incidencias.',
            error: e,
            onReintentar: () => ref.invalidate(incidenciasAbiertasProvider),
          ),
        ],
      ),
      builder: (l) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(incidenciasAbiertasProvider),
        child: l.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                children: const [
                  Vacio(icono: Icons.check_circle_outline, texto: 'No hay incidencias abiertas. ¡Todo en orden!'),
                ],
              )
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                itemCount: l.length,
                itemBuilder: (_, idx) => _FilaIncidencia(vista: l[idx], completa: true),
              ),
      ),
    );
  }
}

class _FilaIncidencia extends ConsumerWidget {
  const _FilaIncidencia({required this.vista, this.completa = false});

  final IncidenciaVista vista;
  final bool completa;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = vista.incidencia;
    final r = vista.recurso;
    final esPuesto = r.tipo == TipoRecurso.puesto;
    final bloqueado = r.bloqueo != null && r.bloqueo!.fin.isAfter(ref.read(relojProvider)());
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Tarjeta(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(iconoIncidencia(i.tipo), color: AppColors.ambarTexto),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${r.codigo} · ${etiquetaIncidencia(i.tipo)}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text(
                        '${i.confirmaciones} aviso${i.confirmaciones == 1 ? '' : 's'} · '
                        '${i.utilizable ? 'se puede usar' : 'no se puede usar'} · ${fechaHora(i.apertura)}',
                        style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (completa && i.descripcion.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(i.descripcion),
            ],
            if (completa && i.fotoPath != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => _verFoto(context, ref, i.fotoPath!),
                    icon: const Icon(Icons.photo_outlined, size: 16),
                    label: const Text('Ver foto adjunta'),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (esPuesto && !bloqueado)
                  TextButton.icon(
                    onPressed: () => mostrarBloquearPuesto(context, ref, r),
                    icon: const Icon(Icons.block, size: 18),
                    label: const Text('Bloquear'),
                  ),
                const SizedBox(width: 6),
                FilledButton.tonalIcon(
                  // El tema da ancho infinito a los botones rellenos; dentro de
                  // una fila eso impedía pintar el botón.
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                  onPressed: () => ejecutar(
                      context, () => ref.read(incidenciasRepositoryProvider).resolverIncidencia(i.id),
                      exito: 'Incidencia resuelta.'),
                  icon: const Icon(Icons.check, size: 18),
                  label: const Text('Resuelta'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _verFoto(BuildContext context, WidgetRef ref, String fotoPath) async {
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

// ---------------------------------------------------------------------------
// Inventario: CU-23 GestionarInventario, CU-24 RegistrarIncidencia y revisión
// de devoluciones (CU-22).
// ---------------------------------------------------------------------------
class _Inventario extends ConsumerWidget {
  const _Inventario();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalogo = ref.watch(catalogoProvider);
    final pendientes = ref.watch(devolucionesPendientesProvider).valueOrNull ?? const [];
    final repo = ref.read(materialRepositoryProvider);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (pendientes.isNotEmpty) ...[
                  const TituloSeccion('Devoluciones pendientes de revisión'),
                  for (final p in pendientes)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Tarjeta(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text('${p.recurso.nombre} (${p.recurso.codigo})',
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              '${p.usuario?.nombre ?? ''} · devuelto ${p.prestamo.devolucion == null ? '' : hhmm(p.prestamo.devolucion!)}'
                              '${p.prestamo.conRetraso ? ' · CON RETRASO' : ''}',
                              style: TextStyle(
                                  fontSize: 12.5,
                                  color: p.prestamo.conRetraso ? AppColors.rojoOcupado : AppColors.grisPizarra),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () async {
                                      final desc = await _pedirTexto(context, 'Describe los daños');
                                      if (desc == null || !context.mounted) return;
                                      await ejecutar(context,
                                          () => repo.confirmarRevision(p.prestamo.id, conDanos: true, descripcion: desc),
                                          exito: 'Registrado con daños: pasa a mantenimiento.');
                                    },
                                    child: const Text('Con daños'),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: FilledButton(
                                    onPressed: () => ejecutar(context, () => repo.confirmarRevision(p.prestamo.id),
                                        exito: 'Devolución confirmada.'),
                                    child: const Text('Todo bien'),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                TituloSeccion(
                  'Inventario de préstamo',
                  accion: TextButton.icon(
                    onPressed: () => _alta(context, ref),
                    icon: const Icon(Icons.add),
                    label: const Text('Alta'),
                  ),
                ),
              ],
            ),
          ),
        ),
        ...catalogo.when(
          loading: () => const [
            SliverToBoxAdapter(
              child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
            ),
          ],
          error: (e, _) => [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              sliver: SliverToBoxAdapter(
                child: CajaInfo(texto: e.toString(), icono: Icons.error_outline, color: AppColors.rojoOcupado),
              ),
            ),
          ],
          data: (lista) => [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
              sliver: SliverList.builder(
                itemCount: lista.length,
                itemBuilder: (context, i) {
                  final m = lista[i];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      leading: Icon(iconoCategoria(m.recurso.categoria), color: AppColors.azulTinta),
                      title: Text(m.recurso.nombre),
                      subtitle: Text(m.recurso.codigo),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          chipMaterial(m.estado),
                          PopupMenuButton<String>(
                            useRootNavigator: true,
                            onSelected: (v) => _accionMaterial(context, ref, m, v),
                            itemBuilder: (_) => [
                              const PopupMenuItem(value: 'editar', child: Text('Modificar')),
                              const PopupMenuItem(value: 'etiqueta', child: Text('Grabar etiqueta NFC nueva')),
                              if (m.estado != EstadoMaterial.mantenimiento)
                                const PopupMenuItem(value: 'incidencia', child: Text('Registrar incidencia')),
                              const PopupMenuItem(value: 'baja', child: Text('Dar de baja')),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _accionMaterial(BuildContext context, WidgetRef ref, MaterialVista m, String accion) async {
    final repo = ref.read(materialRepositoryProvider);
    switch (accion) {
      case 'editar':
        final nombre = await _pedirTexto(context, 'Nuevo nombre', inicial: m.recurso.nombre);
        if (nombre == null || !context.mounted) return;
        await ejecutar(context, () => repo.modificarMaterial(m.recurso.id, nombre: nombre, categoria: m.recurso.categoria),
            exito: 'Material modificado.');
      case 'incidencia':
        final desc = await _pedirTexto(context, 'Describe el daño o la avería');
        if (desc == null || !context.mounted) return;
        await ejecutar(context, () => repo.registrarIncidenciaMaterial(m.recurso.id, desc),
            exito: 'Incidencia registrada: el material pasa a mantenimiento.');
      case 'etiqueta':
        await grabarEtiquetaRecurso(context, ref, m.recurso);
      case 'baja':
        final si = await confirmar(context,
            titulo: 'Dar de baja ${m.recurso.nombre}',
            texto: 'Dejará de aparecer en el catálogo.',
            si: 'Dar de baja',
            peligroso: true);
        if (si && context.mounted) {
          await ejecutar(context, () => repo.bajaMaterial(m.recurso.id), exito: 'Material dado de baja.');
        }
    }
  }

  Future<void> _alta(BuildContext context, WidgetRef ref) async {
    final nombre = TextEditingController();
    final codigo = TextEditingController();
    var categoria = categoriasMaterial.keys.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Alta de material'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nombre, decoration: const InputDecoration(labelText: 'Nombre')),
                const SizedBox(height: 10),
                TextField(controller: codigo, decoration: const InputDecoration(labelText: 'Código (MAT-050)')),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final e in categoriasMaterial.entries)
                      ChoiceChip(
                        label: Text(e.value),
                        selected: categoria == e.key,
                        onSelected: (_) => setState(() => categoria = e.key),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text('Después tendrás que tocar una etiqueta nueva para vincularla.',
                    style: TextStyle(fontSize: 12.5)),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Siguiente')),
          ],
        ),
      ),
    );
    final textoNombre = nombre.text;
    final textoCodigo = codigo.text;
    if (ok != true || !context.mounted) return;
    final repo = ref.read(materialRepositoryProvider);
    final token = repo.nuevoTokenEtiqueta();
    final grabada = await grabarEtiqueta(context, ref, AppConfig.urlEtiqueta(token));
    if (!grabada || !context.mounted) return;
    await ejecutar(
      context,
      () => repo.altaMaterial(nombre: textoNombre, categoria: categoria, codigo: textoCodigo, token: token),
      exito: 'Material dado de alta con su etiqueta.',
    );
  }
}

Future<String?> _pedirTexto(BuildContext context, String titulo, {String inicial = ''}) {
  final controlador = TextEditingController(text: inicial);
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: TextField(controller: controlador, autofocus: true, maxLines: 3, minLines: 1),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(c, controlador.text.trim()), child: const Text('Aceptar')),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Encontrados: CU-28 PublicarObjetoEncontrado
// ---------------------------------------------------------------------------
class _Encontrados extends ConsumerWidget {
  const _Encontrados();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lista = ref.watch(encontradosProvider).valueOrNull ?? const [];
    final repo = ref.read(objetosRepositoryProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
      children: [
        FilledButton.icon(
          onPressed: () => _publicar(context, ref),
          icon: const Icon(Icons.add),
          label: const Text('Publicar objeto encontrado'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: () => context.push('/escanear'),
          icon: const Icon(Icons.contactless_outlined),
          label: const Text('¿Lleva pegatina? Escanéala para avisar al dueño'),
        ),
        const TituloSeccion('Publicados'),
        if (lista.isEmpty)
          const Vacio(icono: Icons.inventory_2_outlined, texto: 'No hay objetos encontrados pendientes.')
        else
          Card(
            child: Column(
              children: [
                for (final e in lista)
                  ListTile(
                    leading: Icon(iconoCategoria(e.categoria)),
                    title: Text(e.descripcion),
                    subtitle: Text('${e.lugar} · ${fechaCorta(e.fecha)}'),
                    trailing: TextButton(
                      onPressed: () => ejecutar(context, () => repo.marcarEntregado(e.id), exito: 'Marcado como entregado.'),
                      child: const Text('Entregado'),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _publicar(BuildContext context, WidgetRef ref) async {
    final descripcion = TextEditingController();
    final lugar = TextEditingController();
    var categoria = categoriasObjeto.keys.first;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setState) => AlertDialog(
          title: const Text('Objeto encontrado'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    for (final e in categoriasObjeto.entries)
                      ChoiceChip(
                        label: Text(e.value),
                        selected: categoria == e.key,
                        onSelected: (_) => setState(() => categoria = e.key),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(controller: descripcion, decoration: const InputDecoration(labelText: 'Descripción')),
                const SizedBox(height: 10),
                TextField(controller: lugar, decoration: const InputDecoration(labelText: 'Dónde se encontró')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Publicar')),
          ],
        ),
      ),
    );
    final textoDescripcion = descripcion.text;
    final textoLugar = lugar.text;
    if (ok != true || !context.mounted) return;
    await ejecutar(
      context,
      () => ref
          .read(objetosRepositoryProvider)
          .publicarEncontrado(categoria: categoria, descripcion: textoDescripcion, lugar: textoLugar),
      exito: 'Publicado. Se ha cruzado con los objetos marcados como perdidos.',
    );
  }
}
