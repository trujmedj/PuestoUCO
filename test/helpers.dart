import 'package:flutter_test/flutter_test.dart';
import 'package:puesto_uco/core/errores.dart';
import 'package:puesto_uco/data/fake/fake_backend.dart';
import 'package:puesto_uco/domain/modelos.dart';

/// Reloj controlable para los tests (RNF-05: el tiempo lo decide el servidor).
class RelojFalso {
  RelojFalso(this.ahora);
  DateTime ahora;
  DateTime call() => ahora;
  void avanzar(Duration d) => ahora = ahora.add(d);
}

/// Backend vacío con un puesto, una sala, un material y N estudiantes.
FakeBackend backendDePrueba(RelojFalso reloj, {int estudiantes = 3}) {
  final b = FakeBackend(reloj: reloj.call);
  for (var i = 0; i < estudiantes; i++) {
    final id = 'u$i';
    b.perfiles[id] = Perfil(id: id, nombre: 'Estudiante $i Prueba', email: 'e$i@uco.es', rol: Rol.estudiante);
    b.contrasenas['e$i@uco.es'] = 'contrasena';
  }
  b.perfiles['staff'] =
      const Perfil(id: 'staff', nombre: 'Personal Biblioteca', email: 'staff@uco.es', rol: Rol.personal);
  b.recursos['p1'] = const Recurso(
    id: 'p1',
    tipo: TipoRecurso.puesto,
    codigo: 'B-14',
    nombre: 'Puesto B-14',
    token: 'tokpuesto1',
    zona: 'B',
    caracteristicas: {Caracteristica.enchufe},
  );
  b.recursos['p2'] = const Recurso(
    id: 'p2',
    tipo: TipoRecurso.puesto,
    codigo: 'B-15',
    nombre: 'Puesto B-15',
    token: 'tokpuesto2',
    zona: 'B',
  );
  b.recursos['s1'] = const Recurso(
    id: 's1',
    tipo: TipoRecurso.sala,
    codigo: 'SALA-1',
    nombre: 'Sala de grupo 1',
    token: 'toksala01',
    capacidad: 4,
  );
  b.recursos['m1'] = const Recurso(
    id: 'm1',
    tipo: TipoRecurso.material,
    codigo: 'MAT-001',
    nombre: 'Portátil',
    token: 'tokmat001',
    categoria: 'portatiles',
  );
  return b;
}

/// Comprueba el código de una AppException.
Matcher conCodigo(String codigo) =>
    isA<AppException>().having((e) => e.codigo, 'codigo', codigo);
