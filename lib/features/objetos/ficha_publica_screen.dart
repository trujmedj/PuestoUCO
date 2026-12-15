import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// Ficha pública de un objeto perdido (mockup 9, CU-27). En producción es la
/// página estática de GitHub Pages; aquí se muestra igual dentro de la app.
class FichaPublicaScreen extends ConsumerStatefulWidget {
  const FichaPublicaScreen({super.key, required this.token});

  final String token;

  @override
  ConsumerState<FichaPublicaScreen> createState() => _FichaPublicaScreenState();
}

class _FichaPublicaScreenState extends ConsumerState<FichaPublicaScreen> {
  late final Future<FichaPublica?> _ficha = ref.read(objetosRepositoryProvider).fichaPublica(widget.token);
  bool _enviado = false;

  Future<void> _avisar(FichaPublica ficha) async {
    final mensaje = TextEditingController();
    final enviar = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Avisar al dueño'),
        content: TextField(
          controller: mensaje,
          maxLines: 3,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Dónde lo has dejado o cómo puede recuperarlo'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Enviar aviso')),
        ],
      ),
    );
    final texto = mensaje.text;
    if (enviar != true || !mounted) return;
    final ok = await ejecutar(context, () => ref.read(objetosRepositoryProvider).avisarDueno(widget.token, texto),
        exito: 'Aviso enviado. ¡Gracias!');
    if (ok && mounted) setState(() => _enviado = true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.grisPizarra,
        title: Text('${AppConfig.hostEtiquetas}${AppConfig.rutaEtiquetas}?t=${widget.token}', style: const TextStyle(fontSize: 13)),
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => context.canPop() ? context.pop() : context.go('/inicio'),
        ),
      ),
      body: FutureBuilder<FichaPublica?>(
        future: _ficha,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final ficha = snap.data;
          if (ficha == null) {
            return const Vacio(icono: Icons.help_outline, texto: 'Esta pegatina no corresponde a ningún objeto.');
          }
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Center(child: LogoPuesto(tamano: 60)),
              const SizedBox(height: 18),
              Center(
                child: ficha.perdido
                    ? const ChipEstado(texto: 'Objeto perdido', color: AppColors.rojoOcupado, icono: Icons.warning_amber_rounded)
                    : const ChipEstado(texto: 'Tiene dueño', color: AppColors.verdeCampus, icono: Icons.check_circle_outline),
              ),
              const SizedBox(height: 18),
              Tarjeta(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: AppColors.azulTinta.withAlpha(26),
                      child: Icon(iconoCategoria(ficha.categoria), size: 30, color: AppColors.azulTinta),
                    ),
                    const SizedBox(height: 10),
                    Text(ficha.nombre, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(
                      ficha.perdido
                          ? 'Su dueño lo está buscando.${ficha.descripcion.isEmpty ? '' : '\n${ficha.descripcion}'}'
                          : 'Este objeto tiene dueño y no está marcado como perdido.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.grisPizarra),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (ficha.perdido && !_enviado)
                FilledButton.icon(
                  onPressed: () => _avisar(ficha),
                  icon: const Icon(Icons.notifications_active_outlined),
                  label: const Text('Avisar al dueño'),
                ),
              if (_enviado)
                const CajaInfo(
                  texto: 'Hemos avisado al dueño. ¡Gracias por tu ayuda!',
                  icono: Icons.favorite_outline,
                  color: AppColors.verdeCampus,
                ),
              const SizedBox(height: 14),
              const CajaInfo(
                texto: 'No necesitas la app ni una cuenta. No verás los datos del dueño ni él los tuyos.',
                icono: Icons.lock_outline,
                color: AppColors.verdeCampus,
              ),
              const SizedBox(height: 30),
              const Center(
                child: Text('PuestoUCO · Universidad de Córdoba',
                    style: TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
              ),
            ],
          );
        },
      ),
    );
  }
}
