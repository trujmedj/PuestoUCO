import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:puesto_uco/core/ajustes.dart';
import 'package:puesto_uco/core/theme.dart';
import 'package:puesto_uco/domain/modelos.dart';
import 'package:puesto_uco/domain/toque_inteligente.dart';
import 'package:puesto_uco/features/auth/login_screen.dart';
import 'package:puesto_uco/features/puestos/reservar_puesto_sheet.dart';
import 'package:puesto_uco/providers.dart';

import 'helpers.dart';

void main() {
  final ajustes = Ajustes.normales(); // 08:30-21:30

  group('Personal de biblioteca', () {
    test('al tocar un puesto libre no se le ofrece reservarlo', () async {
      final ahora = DateTime(2026, 12, 14, 10);
      final b = backendDePrueba(RelojFalso(ahora));
      b.usuarioActualId = 'staff';
      final d = decidirToque(await b.contextoEtiqueta('tokpuesto2'), ahora, ajustes);
      expect(d.sugerida, isNull);
      expect(d.todas, isNot(contains(AccionEtiqueta.reservarAhora)));
      expect(d.todas, contains(AccionEtiqueta.reportarIncidencia));
    });
  });

  group('Horas de inicio tras una reserva ajena', () {
    test('si termina a las 14:31 se ofrece el siguiente cuarto de hora (14:45)', () {
      final ahora = DateTime(2026, 12, 16, 13, 10);
      final ocupados = [Periodo(DateTime(2026, 12, 16, 13, 30), DateTime(2026, 12, 16, 14, 31))];
      final opciones = opcionesInicioDisponibles(ahora, ajustes, manana: false, ocupados: ocupados);
      expect(opciones, isNot(contains(DateTime(2026, 12, 16, 14, 0))));
      expect(opciones, isNot(contains(DateTime(2026, 12, 16, 14, 30))));
      expect(opciones, contains(DateTime(2026, 12, 16, 14, 45)));
      expect(opciones, contains(DateTime(2026, 12, 16, 15, 0)));
    });

    test('no ofrece el cuarto de hora si lo pisa otra reserva', () {
      final ahora = DateTime(2026, 12, 16, 13, 10);
      final ocupados = [
        Periodo(DateTime(2026, 12, 16, 13, 30), DateTime(2026, 12, 16, 14, 31)),
        Periodo(DateTime(2026, 12, 16, 14, 50), DateTime(2026, 12, 16, 16, 0)),
      ];
      final opciones = opcionesInicioDisponibles(ahora, ajustes, manana: false, ocupados: ocupados);
      expect(opciones, isNot(contains(DateTime(2026, 12, 16, 14, 45))));
      expect(opciones, contains(DateTime(2026, 12, 16, 16, 0)));
    });
  });

  group('Recuperar contraseña', () {
    Future<void> abrir(WidgetTester tester) async {
      final b = backendDePrueba(RelojFalso(DateTime(2026, 12, 14, 10)));
      await tester.pumpWidget(ProviderScope(
        overrides: [backendProvider.overrideWithValue(b)],
        child: MaterialApp(theme: construirTema(), home: const LoginScreen()),
      ));
      await tester.tap(find.text('¿Olvidaste la contraseña?'));
      await tester.pumpAndSettle();
      expect(find.text('Recuperar contraseña'), findsOneWidget);
    }

    testWidgets('cancelar cierra el diálogo sin pantalla de error', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Recuperar contraseña'), findsNothing);
    });

    testWidgets('enviar el enlace cierra el diálogo y avisa', (tester) async {
      await abrir(tester);
      await tester.enterText(find.byType(TextFormField).last, 'e0@uco.es');
      await tester.tap(find.text('Enviar enlace'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('Recuperar contraseña'), findsNothing);
      expect(find.textContaining('recibirás un enlace'), findsOneWidget);
    });

    testWidgets('un correo desconocido muestra el error dentro del diálogo', (tester) async {
      await abrir(tester);
      await tester.enterText(find.byType(TextFormField).last, 'nadie@uco.es');
      await tester.tap(find.text('Enviar enlace'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
      expect(find.text('No hay ninguna cuenta con ese correo.'), findsOneWidget);
    });
  });
}
