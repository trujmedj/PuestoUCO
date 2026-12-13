import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/domain/maquina_estados_puesto.dart';
import 'package:puesto_uco/domain/modelos.dart';

void main() {
  const maquina = MaquinaEstadosPuesto(maxPausasDia: 2);

  group('Test-01 MáquinaEstadosPuesto: transiciones válidas', () {
    test('Libre → Reservado → Ocupado → Pausado → Ocupado → Libre', () {
      var e = EstadoRecurso.libre;
      e = maquina.siguiente(e, EventoPuesto.reservar);
      expect(e, EstadoRecurso.reservado);
      e = maquina.siguiente(e, EventoPuesto.checkIn);
      expect(e, EstadoRecurso.ocupado);
      e = maquina.siguiente(e, EventoPuesto.pausar, pausasHoy: 0);
      expect(e, EstadoRecurso.pausado);
      e = maquina.siguiente(e, EventoPuesto.reanudar);
      expect(e, EstadoRecurso.ocupado);
      e = maquina.siguiente(e, EventoPuesto.liberar);
      expect(e, EstadoRecurso.libre);
    });

    test('los vencimientos liberan el puesto', () {
      expect(maquina.siguiente(EstadoRecurso.reservado, EventoPuesto.vencer), EstadoRecurso.libre);
      expect(maquina.siguiente(EstadoRecurso.pausado, EventoPuesto.vencer), EstadoRecurso.libre);
    });

    test('bloquear y desbloquear', () {
      expect(maquina.siguiente(EstadoRecurso.ocupado, EventoPuesto.bloquear), EstadoRecurso.bloqueado);
      expect(maquina.siguiente(EstadoRecurso.bloqueado, EventoPuesto.desbloquear), EstadoRecurso.libre);
    });

    test('la pausa del pomodoro no cuenta como pausa del día', () {
      expect(
        maquina.siguiente(EstadoRecurso.ocupado, EventoPuesto.pausar, pausasHoy: 2, pomodoro: true),
        EstadoRecurso.pausado,
      );
    });
  });

  group('Test-02 MáquinaEstadosPuesto: transiciones inválidas', () {
    test('pausar un puesto Reservado', () {
      expect(() => maquina.siguiente(EstadoRecurso.reservado, EventoPuesto.pausar),
          throwsA(isA<TransicionNoPermitida>()));
    });

    test('check-in en un puesto Libre', () {
      expect(() => maquina.siguiente(EstadoRecurso.libre, EventoPuesto.checkIn),
          throwsA(isA<TransicionNoPermitida>()));
    });

    test('tercera pausa del día', () {
      expect(() => maquina.siguiente(EstadoRecurso.ocupado, EventoPuesto.pausar, pausasHoy: 2),
          throwsA(isA<TransicionNoPermitida>()));
      expect(maquina.permite(EstadoRecurso.ocupado, EventoPuesto.pausar, pausasHoy: 2), isFalse);
    });

    test('bloquear un puesto ya bloqueado', () {
      expect(() => maquina.siguiente(EstadoRecurso.bloqueado, EventoPuesto.bloquear),
          throwsA(isA<TransicionNoPermitida>()));
    });
  });
}
