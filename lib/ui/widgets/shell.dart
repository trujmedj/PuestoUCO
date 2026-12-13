import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';

/// Barra de navegación inferior con el botón central «Escanear» siempre
/// visible (apartado 1.2.2). El personal ve «Gestión» en lugar de «Mis reservas».
class ShellPrincipal extends ConsumerWidget {
  const ShellPrincipal({super.key, required this.shell});

  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(sesionProvider).valueOrNull;
    final esPersonal = perfil?.esPersonal ?? false;
    final items = <_ItemNav>[
      const _ItemNav(0, Icons.home_outlined, Icons.home, 'Inicio'),
      const _ItemNav(1, Icons.map_outlined, Icons.map, 'Mapa'),
      esPersonal
          ? const _ItemNav(3, Icons.admin_panel_settings_outlined, Icons.admin_panel_settings, 'Gestión')
          : const _ItemNav(2, Icons.event_note_outlined, Icons.event_note, 'Mis reservas'),
      const _ItemNav(4, Icons.person_outline, Icons.person, 'Perfil'),
    ];

    Widget boton(_ItemNav i) {
      final activo = shell.currentIndex == i.rama;
      final color = activo ? AppColors.verdeCampus : AppColors.grisPizarra;
      return Expanded(
        child: Semantics(
          button: true,
          selected: activo,
          label: i.texto,
          excludeSemantics: true,
          child: InkWell(
            onTap: () => shell.goBranch(i.rama, initialLocation: i.rama == shell.currentIndex),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(activo ? i.iconoActivo : i.icono, color: color),
                  const SizedBox(height: 2),
                  Text(i.texto,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: color, fontWeight: activo ? FontWeight.w600 : null)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      body: _OyenteAvisos(child: shell),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: Semantics(
        label: 'Escanear etiqueta',
        child: FloatingActionButton(
          heroTag: 'escanear',
          backgroundColor: AppColors.verdeCampus,
          foregroundColor: Colors.white,
          shape: const CircleBorder(),
          onPressed: () => context.push('/escanear'),
          child: const Icon(Icons.contactless_outlined, size: 30),
        ),
      ),
      bottomNavigationBar: BottomAppBar(
        height: 64,
        padding: EdgeInsets.zero,
        color: Colors.white,
        shape: const CircularNotchedRectangle(),
        notchMargin: 6,
        child: Row(
          children: [
            boton(items[0]),
            boton(items[1]),
            const SizedBox(width: 72),
            boton(items[2]),
            boton(items[3]),
          ],
        ),
      ),
    );
  }
}

class _ItemNav {
  const _ItemNav(this.rama, this.icono, this.iconoActivo, this.texto);
  final int rama;
  final IconData icono;
  final IconData iconoActivo;
  final String texto;
}

/// Muestra los avisos nuevos como mensajes en pantalla; las alertas
/// importantes además vibran (equivale a las notificaciones push/locales).
class _OyenteAvisos extends ConsumerStatefulWidget {
  const _OyenteAvisos({required this.child});

  final Widget child;

  @override
  ConsumerState<_OyenteAvisos> createState() => _OyenteAvisosState();
}

class _OyenteAvisosState extends ConsumerState<_OyenteAvisos> {
  final Set<String> _vistos = {};
  bool _iniciado = false;

  @override
  void initState() {
    super.initState();
    final actuales = ref.read(avisosProvider).valueOrNull;
    if (actuales != null) {
      _vistos.addAll(actuales.map((a) => a.id));
      _iniciado = true;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<List<Aviso>>>(avisosProvider, (anterior, siguiente) {
      final lista = siguiente.valueOrNull;
      if (lista == null) return;
      if (!_iniciado) {
        _vistos.addAll(lista.map((a) => a.id));
        _iniciado = true;
        return;
      }
      final nuevos = lista.where((a) => !_vistos.contains(a.id) && !a.leido).toList();
      _vistos.addAll(lista.map((a) => a.id));
      if (nuevos.isEmpty) return;
      final aviso = nuevos.first;
      if (aviso.importante) HapticFeedback.heavyImpact();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: aviso.importante ? AppColors.ambarAviso : AppColors.azulTinta,
        duration: Duration(seconds: aviso.importante ? 6 : 3),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(aviso.titulo,
                style: TextStyle(
                    fontWeight: FontWeight.w700, color: aviso.importante ? Colors.black : Colors.white)),
            Text(aviso.cuerpo, style: TextStyle(color: aviso.importante ? Colors.black87 : Colors.white)),
          ],
        ),
        action: SnackBarAction(
          label: 'Ver',
          textColor: aviso.importante ? Colors.black : Colors.white,
          onPressed: () => context.go('/perfil/avisos'),
        ),
      ));
    });
    return widget.child;
  }
}
