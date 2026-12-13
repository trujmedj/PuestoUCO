import 'modelos.dart';

class ResultadoDevolucion {
  const ResultadoDevolucion({required this.estadoFinal, required this.sumaStrike});

  final EstadoMaterial estadoFinal;
  final bool sumaStrike;
}

/// Reglas de la devolución (CU-22, Test-11): con daños pasa a mantenimiento sin
/// strike; fuera de plazo queda disponible y suma un strike por retraso.
ResultadoDevolucion evaluarDevolucion({
  required DateTime devolucion,
  required DateTime plazo,
  required bool conDanos,
}) {
  if (conDanos) {
    return const ResultadoDevolucion(
        estadoFinal: EstadoMaterial.mantenimiento, sumaStrike: false);
  }
  final tarde = devolucion.isAfter(plazo);
  return ResultadoDevolucion(estadoFinal: EstadoMaterial.disponible, sumaStrike: tarde);
}

/// Estado visible de un material a partir de sus préstamos.
EstadoMaterial estadoMaterial(Recurso recurso, Iterable<Prestamo> prestamos, DateTime ahora) {
  if (recurso.enMantenimiento) return EstadoMaterial.mantenimiento;
  for (final p in prestamos) {
    if (p.recursoId != recurso.id) continue;
    if (p.estado == EstadoPrestamo.activo) {
      return p.retrasado(ahora) ? EstadoMaterial.retrasado : EstadoMaterial.prestado;
    }
    if (p.estado == EstadoPrestamo.pendienteRevision) return EstadoMaterial.prestado;
  }
  for (final p in prestamos) {
    if (p.recursoId == recurso.id &&
        p.estado == EstadoPrestamo.reservado &&
        p.recogerAntes != null &&
        ahora.isBefore(p.recogerAntes!)) {
      return EstadoMaterial.reservado;
    }
  }
  return EstadoMaterial.disponible;
}
