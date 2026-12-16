import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:puesto_uco/core/router.dart';
import 'package:puesto_uco/core/theme.dart';
import 'package:puesto_uco/providers.dart';

import 'helpers.dart';

void main() {
  Future<String> irA(WidgetTester tester, String usuario, String ruta) async {
    final b = backendDePrueba(RelojFalso(DateTime(2026, 12, 14, 10)));
    b.usuarioActualId = usuario;
    final contenedor = ProviderContainer(overrides: [backendProvider.overrideWithValue(b)]);
    addTearDown(contenedor.dispose);
    final router = contenedor.read(routerProvider);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: contenedor,
      child: MaterialApp.router(theme: construirTema(), routerConfig: router),
    ));
    await tester.pump(const Duration(seconds: 1));
    router.go(ruta);
    await tester.pump(const Duration(seconds: 1));
    final destino = router.routerDelegate.currentConfiguration.uri.path;
    // Se desmonta la app para cancelar los temporizadores de las pantallas.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    return destino;
  }

  group('Rutas del personal de biblioteca', () {
    for (final ruta in ['/reservas', '/inicio/objetos', '/inicio/estudio', '/inicio/mejor-hora']) {
      testWidgets('el personal no entra en $ruta: va a Gestión', (tester) async {
        expect(await irA(tester, 'staff', ruta), '/gestion');
      });
    }

    testWidgets('un estudiante sí entra en /reservas y no en /gestion', (tester) async {
      expect(await irA(tester, 'u0', '/reservas'), '/reservas');
      expect(await irA(tester, 'u0', '/gestion'), '/inicio');
    });
  });
}
