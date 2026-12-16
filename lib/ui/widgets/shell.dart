import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errores.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import 'comunes.dart';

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
  bool _dialogoRecuperacionAbierto = false;

  @override
  void initState() {
    super.initState();
    final actuales = ref.read(avisosProvider).valueOrNull;
    if (actuales != null) {
      _vistos.addAll(actuales.map((a) => a.id));
      _iniciado = true;
    }
    if (ref.read(authRepositoryProvider).recuperacionPendiente) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _mostrarNuevaContrasena());
    }
  }

  Future<void> _mostrarNuevaContrasena() async {
    if (_dialogoRecuperacionAbierto || !mounted) return;
    _dialogoRecuperacionAbierto = true;
    try {
      final guardada = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const _DialogoNuevaContrasena(),
      );
      if (guardada == true && mounted) mostrarMensaje(context, 'Contraseña actualizada correctamente.');
    } finally {
      _dialogoRecuperacionAbierto = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<bool>>(recuperacionPendienteProvider, (_, siguiente) {
      if (siguiente.valueOrNull == true) _mostrarNuevaContrasena();
    });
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
        // Con botón de acción el aviso se quedaba fijo para siempre: se fuerza
        // a que desaparezca al cumplirse la duración.
        persist: false,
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

/// Diálogo para elegir la contraseña nueva tras abrir el enlace de
/// recuperación. Tiene estado propio para que los controladores de los campos
/// no se liberen mientras el diálogo aún se está cerrando.
class _DialogoNuevaContrasena extends ConsumerStatefulWidget {
  const _DialogoNuevaContrasena();

  @override
  ConsumerState<_DialogoNuevaContrasena> createState() => _DialogoNuevaContrasenaState();
}

class _DialogoNuevaContrasenaState extends ConsumerState<_DialogoNuevaContrasena> {
  final _p1 = TextEditingController();
  final _p2 = TextEditingController();
  final _formulario = GlobalKey<FormState>();
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _p1.dispose();
    _p2.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    if (!_formulario.currentState!.validate()) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await ref.read(authRepositoryProvider).actualizarContrasena(_p1.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = mensajeDeError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nueva contraseña'),
      content: SingleChildScrollView(
        child: Form(
          key: _formulario,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Elige tu nueva contraseña para PuestoUCO (mínimo 8 caracteres).'),
              const SizedBox(height: 12),
              TextFormField(
                controller: _p1,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Nueva contraseña'),
                validator: (v) => (v == null || v.length < 8) ? 'Mínimo 8 caracteres' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _p2,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Repetir contraseña'),
                validator: (v) => v != _p1.text ? 'Las contraseñas no coinciden' : null,
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                CajaInfo(texto: _error!, icono: Icons.error_outline, color: AppColors.rojoOcupado),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _guardando
              ? null
              : () {
                  ref.read(authRepositoryProvider).limpiarRecuperacionPendiente();
                  Navigator.of(context).pop(false);
                },
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: Text(_guardando ? 'Guardando…' : 'Guardar'),
        ),
      ],
    );
  }
}
