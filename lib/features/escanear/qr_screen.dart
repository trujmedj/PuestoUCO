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

class _QrScreenState extends State<QrScreen> {
  final MobileScannerController _controlador = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    formats: const [BarcodeFormat.qrCode],
  );
  bool _hecho = false;

  @override
  void dispose() {
    _controlador.dispose();
    super.dispose();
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
      body: Stack(
        children: [
          MobileScanner(controller: _controlador, onDetect: _detectado),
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
    );
  }
}
