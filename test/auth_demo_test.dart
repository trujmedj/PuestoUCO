import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:puesto_uco/core/theme.dart';
import 'package:puesto_uco/data/fake/fake_backend.dart' show contrasenaDemo;
import 'package:puesto_uco/features/auth/login_screen.dart';
import 'package:puesto_uco/providers.dart';
import 'package:puesto_uco/ui/widgets/comunes.dart';

import 'helpers.dart';

void main() {
  late RelojFalso reloj;

  setUp(() => reloj = RelojFalso(DateTime(2026, 12, 16, 12, 0)));

  group('Auth: registro duplicado, recuperación y usuarios demo', () {
    test('no permite registrar un correo que ya está registrado', () async {
      final b = backendDePrueba(reloj);
      await expectLater(
        b.registrar('Duplicado', 'e0@uco.es', 'password123'),
        throwsA(conCodigo('CORREO_EN_USO')),
      );
    });

    test('recuperarContrasena valida dominio y existencia', () async {
      final b = backendDePrueba(reloj);
      await expectLater(
        b.recuperarContrasena('otro@gmail.com'),
        throwsA(conCodigo('CORREO_NO_INSTITUCIONAL')),
      );
      await expectLater(
        b.recuperarContrasena('noexiste@uco.es'),
        throwsA(conCodigo('USUARIO_NO_ENCONTRADO')),
      );
      await b.recuperarContrasena('e0@uco.es');
    });

    test('usuariosDemo devuelve todos los usuarios con el personal primero', () async {
      final b = backendDePrueba(reloj, estudiantes: 2);
      final lista = await b.usuariosDemo();
      expect(lista.length, 3);
      expect(lista.first.esPersonal, isTrue);
    });
  });

  group('LoginScreen: logo, recuperación y desplegable de demos', () {
    testWidgets('muestra el logo y el desplegable de demos inicia sesión automáticamente', (tester) async {
      final b = backendDePrueba(reloj, estudiantes: 2);
      b.contrasenas['staff@uco.es'] = contrasenaDemo;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [backendProvider.overrideWithValue(b)],
          child: MaterialApp(theme: construirTema(), home: const LoginScreen()),
        ),
      );

      expect(find.byType(LogoPuesto), findsOneWidget);
      expect(find.text('Acceso rápido para demos'), findsOneWidget);

      await tester.ensureVisible(find.text('Acceso rápido para demos'));
      await tester.tap(find.text('Acceso rápido para demos'));
      await tester.pumpAndSettle();

      expect(find.text('Personal Biblioteca'), findsOneWidget);
      expect(find.text('Estudiante 0 Prueba'), findsOneWidget);

      await tester.ensureVisible(find.text('Personal Biblioteca'));
      await tester.tap(find.text('Personal Biblioteca'));
      await tester.pumpAndSettle();

      expect(b.usuarioActual?.email, 'staff@uco.es');
    });

    testWidgets('abre el diálogo de recuperar contraseña', (tester) async {
      final b = backendDePrueba(reloj);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [backendProvider.overrideWithValue(b)],
          child: MaterialApp(theme: construirTema(), home: const LoginScreen()),
        ),
      );

      await tester.tap(find.text('¿Olvidaste la contraseña?'));
      await tester.pumpAndSettle();

      expect(find.text('Recuperar contraseña'), findsOneWidget);
      expect(find.text('Enviar enlace'), findsOneWidget);
    });
  });
}
