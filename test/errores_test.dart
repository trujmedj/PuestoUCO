import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/core/errores.dart';

void main() {
  group('Errores de PostgREST', () {
    test('función RPC inexistente (PGRST202) da un mensaje claro en español', () {
      final e = AppException.desdePostgrest(
        codigo: 'PGRST202',
        mensaje: 'Could not find the function public.vincular_etiqueta_objeto(p_objeto, p_token) in the schema cache',
        detalle: 'Searched for the function public.vincular_etiqueta_objeto with parameters p_objeto, p_token '
            'or with a single unnamed json/jsonb parameter, but no matches were found in the schema cache.',
      );
      expect(e.codigo, 'FUNCION_NO_DISPONIBLE');
      expect(e.mensaje, contains('falta aplicar'));
      expect(e.mensaje, isNot(contains('schema cache')));
      expect(mensajeDeError(e), e.mensaje);
    });

    test('los códigos de negocio se siguen traduciendo igual', () {
      final e = AppException.desdePostgrest(codigo: 'P0001', mensaje: 'OBJETO_PERDIDO', detalle: null);
      expect(e.codigo, 'OBJETO_PERDIDO');
      expect(e.mensaje, contains('marcado como perdido'));
    });
  });
}
