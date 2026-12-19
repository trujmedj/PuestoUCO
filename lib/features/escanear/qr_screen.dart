import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../ui/widgets/comunes.dart';

/// Alternativa de accesibilidad al NFC (RF-04): lee el QR con el mismo
/// contenido que la etiqueta y devuelve el texto leído.
class QrScreen extends StatefulWidget {
  const QrScreen({super.key});

  @override
  State<QrScreen> createState() => _QrScreenState();
}

class _QrScreenState extends State<QrScreen> with WidgetsBindingObserver {
  final MobileScannerController _controlador = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _hecho = false;
  bool _reintentando = false;
  bool _estuvoOculta = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controlador.dispose();
    super.dispose();
  }

  /// Si la cámara falló por falta de permiso y el usuario lo concede en
  /// Ajustes, al volver se abre sola: el paquete no reintenta en ese caso.
  /// El diálogo de permiso del sistema no oculta la app (solo la deja
  /// inactiva), así que denegarlo no provoca otra petición inmediata.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _estuvoOculta = true;
      case AppLifecycleState.resumed:
        final volviaDeFuera = _estuvoOculta;
        _estuvoOculta = false;
        if (volviaDeFuera && _controlador.value.error != null) _reintentar();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  Future<void> _reintentar() async {
    if (_reintentando) return;
    _reintentando = true;
    try {
      await _controlador.stop();
      await _controlador.start();
    } finally {
      _reintentando = false;
    }
  }

  void _detectado(BarcodeCapture captura) {
    if (_hecho) return;
    for (final b in captura.barcodes) {
      final valor = b.rawValue;
      if (valor != null && valor.isNotEmpty) {
        _hecho = true;
        Navigator.of(context).pop(valor);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BarraPuesto(titulo: 'Escanear código QR', subtitulo: 'Enfoca el QR junto a la etiqueta'),
      body: MobileScanner(
        controller: _controlador,
        onDetect: _detectado,
        // En las versiones de release el paquete enseña siempre «An unexpected
        // error occurred»; aquí se muestra la causa real y cómo resolverla.
        errorBuilder: (context, error, _) => ErrorCamaraQr(error: error, reintentar: _reintentar),
        // El marco y el aviso van en el overlay del escáner: así solo se pintan
        // con la cámara en marcha y no tapan (ni bloquean) la pantalla de error.
        overlayBuilder: (context, limites) => _GuiaEnfoque(tamano: limites.biggest),
      ),
    );
  }
}

/// Marco de enfoque y aviso que se superponen a la imagen de la cámara.
class _GuiaEnfoque extends StatelessWidget {
  const _GuiaEnfoque({required this.tamano});

  final Size tamano;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox.fromSize(
        size: tamano,
        child: Stack(
          children: [
            Center(
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  border: Border.all(color: Colors.white, width: 3),
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
            ),
            const Positioned(
              left: 24,
              right: 24,
              bottom: 40,
              child: Card(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: Text('El QR pasa los mismos controles que el NFC: sesión iniciada y red de la universidad.'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pantalla que sustituye a la cámara cuando no se ha podido abrir.
class ErrorCamaraQr extends StatelessWidget {
  const ErrorCamaraQr({super.key, required this.error, required this.reintentar});

  final MobileScannerException error;
  final Future<void> Function() reintentar;

  @override
  Widget build(BuildContext context) {
    final (String titulo, String texto) = switch (error.errorCode) {
      MobileScannerErrorCode.permissionDenied => (
          'Sin permiso de cámara',
          'Pulsa «Reintentar» y permite el uso de la cámara. Si no aparece la pregunta, actívala en '
              'Ajustes → Aplicaciones → PuestoUCO → Permisos → Cámara y vuelve a esta pantalla.',
        ),
      MobileScannerErrorCode.unsupported => (
          'No hay cámara disponible',
          'Este dispositivo no tiene una cámara que se pueda usar. Usa la etiqueta NFC.',
        ),
      MobileScannerErrorCode.controllerAlreadyInitialized => (
          'La cámara ya estaba abierta',
          'Pulsa «Reintentar». Si sigue igual, sal de esta pantalla y vuelve a entrar.',
        ),
      _ => (
          'No se ha podido abrir la cámara',
          'Puede que otra app la esté usando. Ciérrala y pulsa «Reintentar».',
        ),
    };
    final detalle = [error.errorDetails?.code, error.errorDetails?.message]
        .whereType<String>()
        .where((t) => t.isNotEmpty)
        .join(' · ');

    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, color: Colors.white, size: 48),
              const SizedBox(height: 12),
              Text(titulo,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(texto, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
              if (detalle.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(detalle,
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white38, fontSize: 12)),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: reintentar,
                icon: const Icon(Icons.refresh),
                label: const Text('Reintentar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
