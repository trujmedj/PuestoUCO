import 'modelos.dart';

/// Textos visibles asociados a los enumerados del dominio.

String etiquetaIncidencia(TipoIncidencia t) => switch (t) {
      TipoIncidencia.enchufe => 'Enchufe',
      TipoIncidencia.silla => 'Silla',
      TipoIncidencia.mesa => 'Mesa',
      TipoIncidencia.luz => 'Luz',
      TipoIncidencia.limpieza => 'Limpieza',
      TipoIncidencia.otro => 'Otro',
      TipoIncidencia.material => 'Daño del material',
    };

String textoEstadoRecurso(EstadoRecurso e) => switch (e) {
      EstadoRecurso.libre => 'Libre',
      EstadoRecurso.reservado => 'Reservado',
      EstadoRecurso.ocupado => 'Ocupado',
      EstadoRecurso.pausado => 'Pausado',
      EstadoRecurso.bloqueado => 'Bloqueado',
    };

String textoEstadoMaterial(EstadoMaterial e) => switch (e) {
      EstadoMaterial.disponible => 'Disponible',
      EstadoMaterial.reservado => 'Reservado',
      EstadoMaterial.prestado => 'Prestado',
      EstadoMaterial.retrasado => 'Retrasado',
      EstadoMaterial.mantenimiento => 'Mantenimiento',
    };

String textoCaracteristica(Caracteristica c) => switch (c) {
      Caracteristica.enchufe => 'Enchufe',
      Caracteristica.silencio => 'Silencio',
      Caracteristica.accesible => 'Accesible',
    };

String textoCaracteristicas(Set<Caracteristica> c) =>
    Caracteristica.values.where(c.contains).map(textoCaracteristica).join(' · ');

String textoMotivo(MotivoLiberacion? m, EstadoReserva e) {
  if (m == null) return e.name;
  return switch (m) {
    MotivoLiberacion.usuario => e == EstadoReserva.cancelada ? 'Cancelada' : 'Liberada por ti',
    MotivoLiberacion.noShow => 'No-show (sin check-in)',
    MotivoLiberacion.pausaVencida => 'Pausa vencida',
    MotivoLiberacion.finTiempo => 'Completada',
    MotivoLiberacion.bloqueo => 'Cancelada por bloqueo',
    MotivoLiberacion.sinQuorum => 'Sin quórum',
  };
}

const categoriasMaterial = <String, String>{
  'portatiles': 'Portátiles',
  'calculadoras': 'Calculadoras',
  'auriculares': 'Auriculares',
  'cargadores': 'Cargadores',
  'cables': 'Cables',
};

const categoriasObjeto = <String, String>{
  'mochila': 'Mochila',
  'auriculares': 'Auriculares',
  'portatil': 'Portátil',
  'llaves': 'Llaves',
  'botella': 'Botella',
  'estuche': 'Estuche',
  'cartera': 'Cartera',
  'otro': 'Otro',
};

const motivosBloqueo = ['Avería', 'Examen', 'Limpieza', 'Otro'];
