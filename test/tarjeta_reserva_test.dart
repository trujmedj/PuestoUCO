import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/core/ajustes.dart';
import 'package:puesto_uco/core/theme.dart';
import 'package:puesto_uco/domain/modelos.dart';
import 'package:puesto_uco/ui/widgets/tarjeta_reserva.dart';

void main() {
  final inicio = DateTime(2026, 12, 14, 10);
  final ajustes = Ajustes.normales();

  Reserva reserva(EstadoReserva estado, {DateTime? pausaHasta}) => Reserva(
        id: 'r1',
        usuarioId: 'u0',
        recursoId: 'p1',
        tipo: TipoRecurso.puesto,
        periodo: Periodo(inicio, inicio.add(const Duration(hours: 2))),
        estado: estado,
        creada: inicio,
        checkIn: estado == EstadoReserva.reservado ? null : inicio,
        pausaHasta: pausaHasta,
        pausasUsadas: pausaHasta == null ? 0 : 1,
      );

  Future<void> pintar(WidgetTester tester, Reserva r, DateTime ahora) {
    return tester.pumpWidget(MaterialApp(
      theme: construirTema(),
      home: Scaffold(body: TarjetaReservaActiva(reserva: r, ajustes: ajustes, ahora: ahora)),
    ));
  }

  Color colorCuentaAtras(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('cuenta_atras'))).style!.color!;

  group('Test-10 TarjetaReservaActiva: estados visuales', () {
    testWidgets('Reservado muestra la cuenta atrás del check-in en ámbar', (tester) async {
      await pintar(tester, reserva(EstadoReserva.reservado), inicio.add(const Duration(minutes: 10, seconds: 28)));
      expect(find.text('04:32'), findsOneWidget);
      expect(find.text('Reservado'), findsOneWidget);
      expect(find.text('para hacer check-in'), findsOneWidget);
      expect(colorCuentaAtras(tester), AppColors.ambarTexto);
    });

    testWidgets('Ocupado en rojo y pasa a ámbar en los últimos 5 min', (tester) async {
      final r = reserva(EstadoReserva.ocupado);
      await pintar(tester, r, inicio.add(const Duration(minutes: 30)));
      expect(find.text('Ocupado'), findsOneWidget);
      expect(find.text('1:30:00'), findsOneWidget);
      expect(colorCuentaAtras(tester), AppColors.rojoOcupado);

      await pintar(tester, r, inicio.add(const Duration(hours: 1, minutes: 56)));
      expect(find.text('04:00'), findsOneWidget);
      expect(colorCuentaAtras(tester), AppColors.ambarTexto);
    });

    testWidgets('Pausado muestra el tiempo para volver y las pausas del día', (tester) async {
      final ahora = inicio.add(const Duration(minutes: 40));
      await pintar(tester, reserva(EstadoReserva.pausado, pausaHasta: ahora.add(const Duration(minutes: 24, seconds: 10))),
          ahora);
      expect(find.text('Pausado'), findsOneWidget);
      expect(find.text('24:10'), findsOneWidget);
      expect(find.text('Pausas hoy 1/2'), findsOneWidget);
    });
  });
}
