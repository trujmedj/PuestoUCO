import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/core/config.dart';
import 'package:puesto_uco/domain/etiqueta.dart';

void main() {
  const analizador = AnalizadorEtiqueta();

  group('Test-09 Etiquetas: procesado del contenido', () {
    test('URL válida del sitio de la app devuelve el token', () {
      expect(analizador.token(AppConfig.urlEtiqueta('tokb14')), 'tokb14');
      expect(analizador.token('https://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r?t=abc123'), 'abc123');
      expect(analizador.token('https://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r/index.html?t=abc_12-3'), 'abc_12-3');
    });

    test('URL de otro sitio', () {
      expect(() => analizador.token('https://ejemplo.com/r/?t=abcdef'), throwsA(isA<EtiquetaNoValida>()));
    });

    test('http en lugar de https', () {
      expect(() => analizador.token('http://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r/?t=abcdef'),
          throwsA(isA<EtiquetaNoValida>()));
    });

    test('etiqueta vacía', () {
      expect(() => analizador.token(''), throwsA(isA<EtiquetaNoValida>()));
      expect(() => analizador.token(null), throwsA(isA<EtiquetaNoValida>()));
    });

    test('QR aleatorio', () {
      expect(() => analizador.token('hola mundo'), throwsA(isA<EtiquetaNoValida>()));
      expect(analizador.intentar('WIFI:S:red;T:WPA;P:1234;;'), isNull);
    });

    test('token ausente o mal formado', () {
      expect(() => analizador.token('https://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r/'), throwsA(isA<EtiquetaNoValida>()));
      expect(() => analizador.token('https://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r/?t=ab'), throwsA(isA<EtiquetaNoValida>()));
      expect(() => analizador.token('https://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/otra/?t=abcdef'),
          throwsA(isA<EtiquetaNoValida>()));
    });
  });

  group('Registros NDEF', () {
    test('registro URI con prefijo abreviado https://', () {
      final payload = [0x04, ...utf8.encode('${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r/?t=tokb14')];
      final texto = decodificarRegistroNdef(1, [0x55], payload);
      expect(texto, 'https://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r/?t=tokb14');
      expect(analizador.token(texto), 'tokb14');
    });

    test('registro de texto con prefijo de idioma', () {
      final payload = [0x02, ...utf8.encode('es'), ...utf8.encode('https://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r/?t=abc123')];
      expect(decodificarRegistroNdef(1, [0x54], payload), 'https://${AppConfig.hostEtiquetas}${AppConfig.prefijoPages}/r/?t=abc123');
    });

    test('registros no reconocidos devuelven null', () {
      expect(decodificarRegistroNdef(2, utf8.encode('text/plain'), utf8.encode('x')), isNull);
      expect(decodificarRegistroNdef(1, [0x55], []), isNull);
    });
  });
}
