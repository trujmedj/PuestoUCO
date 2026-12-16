import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:puesto_uco/core/theme.dart';
import 'package:puesto_uco/domain/modelos.dart';
import 'package:puesto_uco/providers.dart';
import 'package:puesto_uco/ui/widgets/incidencias_recurso.dart';

import 'helpers.dart';

void main() {
  Future<void> pintar(WidgetTester tester, String usuario, {bool conIncidencias = true}) async {
    final b = backendDePrueba(RelojFalso(DateTime(2026, 12, 14, 10)));
    if (conIncidencias) {
      await tester.runAsync(() async {
        b.usuarioActualId = 'u0';
        await b.reportarIncidencia(
            recursoId: 'p1', tipo: TipoIncidencia.enchufe, utilizable: false, descripcion: 'No da corriente');
        await b.reportarIncidencia(recursoId: 'p1', tipo: TipoIncidencia.silla, utilizable: true);
        b.usuarioActualId = 'u2';
        await b.reportarIncidencia(recursoId: 'p1', tipo: TipoIncidencia.enchufe, utilizable: false);
      });
    }
    b.usuarioActualId = usuario;
    await tester.pumpWidget(ProviderScope(
      overrides: [backendProvider.overrideWithValue(b)],
      child: MaterialApp(
        theme: construirTema(),
        home: const Scaffold(body: SingleChildScrollView(child: IncidenciasRecurso(recursoId: 'p1', total: 2))),
      ),
    ));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
  }

  group('Detalle de incidencias de un recurso', () {
    for (final usuario in ['u1', 'staff']) {
      testWidgets('$usuario ve el tipo, si se puede usar, los avisos y la descripción', (tester) async {
        await pintar(tester, usuario);
        expect(find.text('2 incidencias abiertas'), findsOneWidget);
        expect(find.text('Enchufe'), findsOneWidget);
        expect(find.text('Silla'), findsOneWidget);
        expect(find.text('No da corriente'), findsOneWidget);
        expect(find.textContaining('No se puede usar · 2 avisos'), findsOneWidget);
        expect(find.textContaining('Se puede usar · 1 aviso ·'), findsOneWidget);
        // Privacidad: nunca aparece quién la reportó.
        expect(find.textContaining('Estudiante'), findsNothing);
        expect(find.textContaining('@uco.es'), findsNothing);
      });
    }

    testWidgets('sin incidencias no pinta nada', (tester) async {
      await pintar(tester, 'u1', conIncidencias: false);
      expect(find.textContaining('incidencia'), findsNothing);
    });
  });
}
