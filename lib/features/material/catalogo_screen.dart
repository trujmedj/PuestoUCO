import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// CU-19 ConsultarCatalogoMaterial (mockup 8).
class CatalogoScreen extends ConsumerStatefulWidget {
  const CatalogoScreen({super.key});

  @override
  ConsumerState<CatalogoScreen> createState() => _CatalogoScreenState();
}

class _CatalogoScreenState extends ConsumerState<CatalogoScreen> {
  String? _categoria;
  bool _buscando = false;
  String _texto = '';

  @override
  Widget build(BuildContext context) {
    final catalogo = ref.watch(catalogoProvider);
    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Préstamo de material',
        subtitulo: 'Catálogo del mostrador',
        acciones: [
          IconButton(
            tooltip: 'Buscar',
            onPressed: () => setState(() {
              _buscando = !_buscando;
              if (!_buscando) _texto = '';
            }),
            icon: Icon(_buscando ? Icons.close : Icons.search),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_buscando) ...[
                    TextField(
                      autofocus: true,
                      decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar material'),
                      onChanged: (v) => setState(() => _texto = v.toLowerCase()),
                    ),
                    const SizedBox(height: 10),
                  ],
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: const Text('Todos'),
                            selected: _categoria == null,
                            onSelected: (_) => setState(() => _categoria = null),
                          ),
                        ),
                        for (final c in categoriasMaterial.entries)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(c.value),
                              selected: _categoria == c.key,
                              onSelected: (_) => setState(() => _categoria = c.key),
                            ),
                          ),
                      ],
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
            data: (lista) {
              final filtrada = lista
                  .where((m) => _categoria == null || m.recurso.categoria == _categoria)
                  .where((m) =>
                      _texto.isEmpty ||
                      m.recurso.nombre.toLowerCase().contains(_texto) ||
                      m.recurso.codigo.toLowerCase().contains(_texto))
                  .toList();
              if (filtrada.isEmpty) {
                return const [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 100),
                    sliver: SliverToBoxAdapter(
                      child: Vacio(icono: Icons.search_off, texto: 'No hay material que coincida.'),
                    ),
                  ),
                ];
              }
              return [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
                  sliver: SliverList.builder(
                    itemCount: filtrada.length,
                    itemBuilder: (context, i) {
                      final m = filtrada[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Tarjeta(
                          onTap: () => context.go('/inicio/material/${m.recurso.id}'),
                          child: Row(
                            children: [
                              Icon(iconoCategoria(m.recurso.categoria), color: AppColors.azulTinta),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(m.recurso.nombre, style: const TextStyle(fontWeight: FontWeight.w700)),
                                    Text('Código ${m.recurso.codigo}',
                                        style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
                                    if (m.miPrestamo != null)
                                      const Text('Tuyo',
                                          style: TextStyle(
                                              fontSize: 12,
                                              color: AppColors.verdeCampus,
                                              fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              ),
                              chipMaterial(m.estado),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ];
            },
          ),
        ],
      ),
    );
  }
}
