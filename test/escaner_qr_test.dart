import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
// El paquete no exporta estos dos tipos, que hacen falta para simular el escáner.
// ignore: implementation_imports
import 'package:mobile_scanner/src/mobile_scanner_view_attributes.dart';
// ignore: implementation_imports
import 'package:mobile_scanner/src/objects/start_options.dart';
import 'package:puesto_uco/core/config.dart';
import 'package:puesto_uco/core/theme.dart';
import 'package:puesto_uco/features/escanear/escanear_screen.dart';
import 'package:puesto_uco/features/escanear/qr_screen.dart';
import 'package:puesto_uco/providers.dart';
import 'package:puesto_uco/services/nfc_service.dart';

import 'helpers.dart';

/// Escáner QR falso: permite denegar el permiso de cámara y «leer» códigos.
class EscanerFalso extends MobileScannerPlatform {
  EscanerFalso({this.permiso = true});

  bool permiso;
  int arranques = 0;
  final codigos = StreamController<BarcodeCapture?>.broadcast();

  void leer(String contenido) => codigos.add(BarcodeCapture(barcodes: [Barcode(rawValue: contenido)]));

  @override
  Stream<BarcodeCapture?> get barcodesStream => codigos.stream;

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions startOptions) async {
    arranques++;
    if (!permiso) {
      throw const MobileScannerException(errorCode: MobileScannerErrorCode.permissionDenied);
    }
    return const MobileScannerViewAttributes(
      currentTorchMode: TorchState.unavailable,
      numberOfCameras: 1,
      size: Size(1080, 1920),
    );
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> dispose() async {}

  @override
  Future<void> updateScanWindow(Rect? window) async {}

  @override
  Widget buildCameraView() => const SizedBox.expand();
}

/// NFC con chip: se queda esperando una etiqueta, como el móvil real.
class NfcEsperando implements NfcService {
  @override
  Future<bool> disponible() async => true;

  @override
  Future<String> leer({Duration timeout = const Duration(seconds: 60)}) => Completer<String>().future;

  @override
  Future<void> grabarUrl(String url, {Duration timeout = const Duration(seconds: 60)}) async {}

  @override
  Future<void> cancelar() async {}
}

void main() {
  late EscanerFalso escaner;

  setUp(() {
    escaner = EscanerFalso();
    MobileScannerPlatform.instance = escaner;
  });

  Future<void> esperar(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> abrirEscanear(WidgetTester tester, NfcService nfc) async {
    final router = GoRouter(
      initialLocation: '/escanear',
      routes: [
        GoRoute(path: '/escanear', builder: (_, __) => const EscanearScreen()),
        GoRoute(
          path: '/r',
          builder: (_, estado) => Scaffold(body: Text('Toque inteligente: ${estado.uri.queryParameters['t']}')),
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        backendProvider.overrideWithValue(backendDePrueba(RelojFalso(DateTime(2026, 12, 19, 10)))),
        nfcServiceProvider.overrideWithValue(nfc),
      ],
      child: MaterialApp.router(theme: construirTema(), routerConfig: router),
    ));
    await esperar(tester);
  }

  group('Escanear sin NFC disponible', () {
    testWidgets('el QR es la acción principal y no se pide acercar el móvil', (tester) async {
      await abrirEscanear(tester, NfcServiceFalso(hayNfc: false));

      expect(find.text('NFC no disponible'), findsOneWidget);
      expect(find.textContaining('no tiene NFC o lo tiene desactivado'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Escanear código QR'), findsOneWidget);
      expect(find.text('Acerca el móvil a la etiqueta'), findsNothing);
      expect(find.text('Acerca el móvil a la pegatina'), findsNothing);
    });

    testWidgets('con NFC el QR queda como alternativa secundaria', (tester) async {
      await abrirEscanear(tester, NfcEsperando());

      expect(find.text('Acerca el móvil a la etiqueta'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, '¿Sin NFC? Escanear código QR'), findsOneWidget);
      expect(find.text('NFC no disponible'), findsNothing);
    });

    testWidgets('un QR de PuestoUCO lleva al toque inteligente de esa etiqueta', (tester) async {
      await abrirEscanear(tester, NfcServiceFalso(hayNfc: false));
      await tester.tap(find.text('Escanear código QR'));
      await esperar(tester);
      expect(find.text('Enfoca el QR junto a la etiqueta'), findsOneWidget);

      escaner.leer(AppConfig.urlEtiqueta('tokpuesto1'));
      await esperar(tester);

      expect(find.text('Toque inteligente: tokpuesto1'), findsOneWidget);
    });

    testWidgets('un QR ajeno se rechaza y se puede volver a escanear', (tester) async {
      await abrirEscanear(tester, NfcServiceFalso(hayNfc: false));
      await tester.tap(find.text('Escanear código QR'));
      await esperar(tester);

      escaner.leer('https://ejemplo.com/tag/123');
      await esperar(tester);

      expect(find.textContaining('Etiqueta no válida'), findsOneWidget);
      expect(find.textContaining('Toque inteligente'), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Escanear código QR'), findsOneWidget);
    });
  });

  group('Escáner QR sin permiso de cámara', () {
    Future<void> abrirQr(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(theme: construirTema(), home: const QrScreen()));
      await esperar(tester);
    }

    testWidgets('«Reintentar» se puede pulsar y abre la cámara al conceder el permiso', (tester) async {
      escaner.permiso = false;
      await abrirQr(tester);
      expect(find.text('Sin permiso de cámara'), findsOneWidget);
      // El marco de enfoque no debe pintarse encima del error ni taparlo.
      expect(find.textContaining('mismos controles que el NFC'), findsNothing);
      expect(escaner.arranques, 1);

      escaner.permiso = true;
      // Antes el marco de enfoque quedaba encima del botón y se tragaba el toque.
      await tester.tap(find.text('Reintentar'));
      await esperar(tester);

      expect(escaner.arranques, 2);
      expect(find.text('Sin permiso de cámara'), findsNothing);
      expect(find.textContaining('mismos controles que el NFC'), findsOneWidget);
    });

    testWidgets('al volver de Ajustes con el permiso concedido se abre sola', (tester) async {
      escaner.permiso = false;
      await abrirQr(tester);
      expect(find.text('Sin permiso de cámara'), findsOneWidget);

      escaner.permiso = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await esperar(tester);

      expect(find.text('Sin permiso de cámara'), findsNothing);
      expect(find.textContaining('mismos controles que el NFC'), findsOneWidget);
    });

    testWidgets('cerrar el diálogo de permiso no vuelve a pedirlo en bucle', (tester) async {
      escaner.permiso = false;
      await abrirQr(tester);

      // El diálogo del sistema solo deja la app inactiva, no oculta.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await esperar(tester);

      expect(escaner.arranques, 1);
      expect(find.text('Sin permiso de cámara'), findsOneWidget);
    });
  });
}
