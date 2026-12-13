/// Backend simulado en memoria. Reproduce las reglas que harán las funciones
/// RPC de PostgreSQL, la restricción de exclusión y la tarea de pg_cron, para
/// poder desarrollar y probar la app antes de tener la base de datos.
library;

import 'dart:async';
import 'dart:math';

import '../../core/ajustes.dart';
import '../../core/config.dart';
import '../../core/errores.dart';
import '../../core/formato.dart';
import '../../domain/estadisticas.dart';
import '../../domain/maquina_estados_puesto.dart';
import '../../domain/modelos.dart';
import '../../domain/reglas_prestamo.dart';
import '../../domain/textos.dart';
import '../../domain/toque_inteligente.dart';
import '../repositorios.dart';

part 'fake_base.dart';
part 'fake_semilla.dart';
part 'fake_auth.dart';
part 'fake_puestos.dart';
part 'fake_salas.dart';
part 'fake_material.dart';
part 'fake_objetos.dart';
part 'fake_estudio.dart';
part 'fake_gestion.dart';

class FakeBackend extends _FakeBase
    with
        _AuthFake,
        _PuestosFake,
        _SalasFake,
        _MaterialFake,
        _ObjetosFake,
        _EstudioFake,
        _GestionFake
    implements Backend {
  /// Backend vacío (para tests). [reloj] permite controlar el tiempo.
  FakeBackend({super.reloj, super.temporizador = false});

  /// Backend con datos de demostración y la tarea periódica activa.
  factory FakeBackend.conDatosDemo({DateTime Function()? reloj, bool temporizador = true}) {
    final b = FakeBackend(reloj: reloj, temporizador: temporizador);
    _sembrarDatosDemo(b);
    return b;
  }
}
