import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../domain/etiqueta.dart';
import '../../providers.dart';
import '../../services/nfc_service.dart';
import '../../ui/widgets/comunes.dart';
import 'qr_screen.dart';

/// CU-03 EscanearEtiqueta (mockup 5, «Antes de escanear»).
class EscanearScreen extends ConsumerStatefulWidget {
  const EscanearScreen({super.key});

  @override
  ConsumerState<EscanearScreen> createState() => _EscanearScreenState();
}

class _EscanearScreenState extends ConsumerState<EscanearScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _pulso =
      AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();
  late final NfcService _nfc = ref.read(nfcServiceProvider);
  bool? _hayNfc;
  bool _procesando = false;
  bool _activo = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _iniciar();
  }

  /// Si el NFC estaba apagado y el usuario lo enciende en Ajustes, al volver
  /// a la app la pantalla empieza a leer sin tener que salir y entrar.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _hayNfc == false && _activo) _iniciar();
  }

  Future<void> _iniciar() async {
    final hay = await _nfc.disponible();
    if (!mounted) return;
    setState(() => _hayNfc = hay);
    if (hay) _bucleLectura();
  }

  /// Lee etiquetas hasta que una sea válida o se salga de la pantalla.
  Future<void> _bucleLectura() async {
    while (mounted && _activo) {
      try {
        final contenido = await _nfc.leer();
        if (!mounted || !_activo) return;
        if (_procesar(contenido)) return;
      } on EtiquetaNoValida {
        if (mounted) mostrarMensaje(context, 'Etiqueta no válida', error: true);
      } on NfcError catch (e) {
        if (mounted && _activo) mostrarMensaje(context, e.mensaje, error: true);
      } catch (_) {
        if (mounted && _activo) mostrarMensaje(context, 'No se pudo leer la etiqueta.', error: true);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  /// Devuelve true si la etiqueta era válida y se navegó al toque inteligente.
  bool _procesar(String contenido) {
    if (_procesando) return false;
    final token = const AnalizadorEtiqueta().intentar(contenido);
    if (token == null) {
      mostrarMensaje(context, 'Etiqueta no válida: no pertenece a PuestoUCO.', error: true);
      return false;
    }
    _procesando = true;
    _activo = false;
    _nfc.cancelar();
    context.pushReplacement('/r?t=$token');
    return true;
  }

  Future<void> _abrirQr() async {
    await _nfc.cancelar();
    _activo = false;
    if (!mounted) return;
    final contenido = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const QrScreen()),
    );
    if (!mounted) return;
    if (contenido != null && _procesar(contenido)) return;
    _activo = true;
    if (_hayNfc == true) _bucleLectura();
  }

  Future<void> _simular() async {
    final etiquetas = ref.read(etiquetasRepositoryProvider).etiquetasDemo();
    final elegida = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Simular etiqueta (sin NFC)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            for (final e in etiquetas)
              ListTile(
                leading: const Icon(Icons.contactless_outlined),
                title: Text(e.nombre),
                subtitle: Text(e.descripcion),
                onTap: () => Navigator.pop(c, e.contenido),
              ),
          ],
        ),
      ),
    );
    if (elegida != null && mounted) _procesar(elegida);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _activo = false;
    _nfc.cancelar();
    _pulso.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final demo = ref.watch(ajustesActualesProvider).modoDemo;
    final sinNfc = _hayNfc == false;
    final mostrarSimulador = kDebugMode || demo || sinNfc;
    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Escanear etiqueta',
        subtitulo: sinNfc ? 'Usa el código QR de la etiqueta' : 'Acerca el móvil a la pegatina',
        acciones: [IconButton(onPressed: () => context.pop(), icon: const Icon(Icons.close), tooltip: 'Cerrar')],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              SizedBox(
                width: 220,
                height: 220,
                // Sin NFC no tiene sentido animar las ondas de «acerca el móvil»:
                // se enseña el icono del QR, que es lo que hay que usar.
                child: sinNfc
                    ? const DecoratedBox(
                        decoration: BoxDecoration(color: AppColors.verdeCampus, shape: BoxShape.circle),
                        child: Icon(Icons.qr_code_2, size: 120, color: Colors.white),
                      )
                    : AnimatedBuilder(
                        animation: _pulso,
                        builder: (context, _) => CustomPaint(painter: _Ondas(_pulso.value)),
                      ),
              ),
              const SizedBox(height: 24),
              Text(
                sinNfc ? 'NFC no disponible' : 'Acerca el móvil a la etiqueta',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.azulTinta),
              ),
              const SizedBox(height: 6),
              Text(
                sinNfc
                    ? 'Este móvil no tiene NFC o lo tiene desactivado.\n'
                        'Escanea el código QR que hay junto a cada etiqueta.'
                    : 'Funciona con la pantalla encendida.\nPuesto, sala, material u objeto: un toque.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.grisPizarra),
              ),
              const SizedBox(height: 20),
              // Sin NFC el QR es la única forma de leer la etiqueta: botón principal.
              if (sinNfc)
                FilledButton.icon(
                  onPressed: _abrirQr,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Escanear código QR'),
                )
              else
                OutlinedButton.icon(
                  onPressed: _abrirQr,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('¿Sin NFC? Escanear código QR'),
                ),
              if (mostrarSimulador) ...[
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: _simular,
                  icon: const Icon(Icons.science_outlined),
                  label: const Text('Simular etiqueta (demo / emulador)'),
                ),
              ],
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}

class _Ondas extends CustomPainter {
  _Ondas(this.t);

  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final centro = size.center(Offset.zero);
    final maxR = size.width / 2;
    for (var i = 0; i < 3; i++) {
      final f = ((t + i / 3) % 1.0);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = AppColors.verdeCampus.withAlpha((255 * (1 - f) * 0.7).round());
      canvas.drawCircle(centro, maxR * (0.35 + 0.65 * f), paint);
    }
    canvas.drawCircle(centro, maxR * 0.3, Paint()..color = AppColors.verdeCampus);
    const icono = Icons.contactless_outlined;
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icono.codePoint),
        style: TextStyle(fontSize: maxR * 0.36, fontFamily: icono.fontFamily, package: icono.fontPackage, color: Colors.white),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, centro - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(_Ondas old) => old.t != t;
}
