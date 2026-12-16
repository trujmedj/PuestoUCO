import '../core/ajustes.dart';
import '../domain/modelos.dart';
import '../domain/toque_inteligente.dart';

// Interfaces de la capa de datos (apartado 1.4.1). Hoy las implementa
// FakeBackend en memoria; mañana una implementación con supabase_flutter que
// llame a las funciones RPC (reservar_puesto, hacer_check_in, pausar...) y se
// suscriba con Realtime. La interfaz de usuario no cambia.
//
// Convenciones:
//  - Los Stream equivalen a suscripciones Realtime (emiten al conectarse y en
//    cada cambio).
//  - Las acciones devuelven Future y lanzan AppException con un código estable.
//  - El usuario lo determina la sesión (auth.uid() en el servidor).

abstract interface class AuthRepository {
  Perfil? get usuarioActual;
  Stream<Perfil?> watchSesion();
  Future<void> iniciarSesion(String email, String contrasena);
  Future<void> registrar(String nombre, String email, String contrasena);
  Future<void> reenviarVerificacion(String email);
  Future<void> recuperarContrasena(String email);
  Future<void> actualizarContrasena(String nuevaContrasena);
  bool get recuperacionPendiente;
  Stream<bool> watchRecuperacionPendiente();
  void limpiarRecuperacionPendiente();
  Future<List<UsuarioDemo>> usuariosDemo();
  Future<void> cerrarSesion();
  Future<void> setRankingVisible(bool visible);

  /// Derecho de supresión (RGPD).
  Future<void> eliminarCuenta();
}

abstract interface class AjustesRepository {
  Ajustes get ajustesActuales;
  Stream<Ajustes> watchAjustes();
  Future<void> setModoDemo(bool demo);
  Future<void> setEnRedUniversidad(bool enRed);
}

abstract interface class AvisosRepository {
  Stream<List<Aviso>> watchAvisos();
  Future<void> marcarLeidos();
}

abstract interface class InicioRepository {
  Stream<ResumenInicio> watchResumenInicio();
}

abstract interface class EtiquetasRepository {
  /// Resuelve el token leído y devuelve lo necesario para el toque inteligente.
  Future<ContextoEtiqueta> contextoEtiqueta(String token);

  /// Etiquetas de ejemplo para probar sin NFC (emulador o modo demo).
  List<EtiquetaDemo> etiquetasDemo();
}

abstract interface class PuestosRepository {
  Future<List<String>> zonas();
  Stream<List<PuestoVista>> watchPuestos(String zona);
  Stream<Reserva?> watchMiReservaPuesto();
  Future<Recurso> recurso(String recursoId);

  /// Periodos ya reservados del recurso en las próximas 48 h.
  Future<List<Periodo>> periodosOcupados(String recursoId, {TipoRecurso? tipo});
  Future<Reserva> reservarPuesto(String recursoId, DateTime inicio, Duration duracion, {bool ahora = false});

  /// Reserva in situ (al escanear un puesto libre): reserva desde ahora y hace
  /// check-in en una única transacción en el servidor.
  Future<Reserva> ocuparPuestoAhora(String recursoId, Duration duracion);
  Future<void> hacerCheckIn(String reservaId);
  Future<void> pausar(String reservaId);
  Future<void> reanudar(String reservaId);
  Future<void> liberar(String reservaId);
  Future<void> ampliarReserva(String reservaId, Duration extra);
  Future<int> pausasHoy();
  Stream<List<Reserva>> watchHistorial();
  Stream<List<Strike>> watchStrikes();
}

abstract interface class IncidenciasRepository {
  Future<ResultadoIncidencia> reportarIncidencia({
    required String recursoId,
    required TipoIncidencia tipo,
    required bool utilizable,
    String descripcion = '',
    String? fotoPath,
  });
  Future<List<Incidencia>> incidenciasAbiertas(String recursoId);
  Stream<List<IncidenciaVista>> watchIncidenciasAbiertas();
  Future<void> resolverIncidencia(String incidenciaId);
  Future<String?> urlFoto(String fotoPath);
}

abstract interface class SalasRepository {
  Stream<List<SalaVista>> watchSalas();
  Stream<List<ReservaSalaVista>> watchMisReservasSala();
  Future<Reserva> reservarSala(
      String salaId, DateTime inicio, Duration duracion, List<String> invitados);
  Future<void> invitar(String reservaId, List<String> emails);
  Future<void> responderInvitacion(String reservaId, bool aceptar);
  Future<void> confirmarLlegada(String reservaId);
}

abstract interface class MaterialRepository {
  Stream<List<MaterialVista>> watchCatalogo();
  Stream<List<PrestamoVista>> watchMisPrestamos();
  Future<void> reservarMaterial(String recursoId);
  Future<void> cancelarReservaMaterial(String prestamoId);
  Future<Prestamo> retirarMaterial(String recursoId);
  Future<void> devolverMaterial(String recursoId);

  // Personal
  Stream<List<PrestamoVista>> watchDevolucionesPendientes();
  Future<void> confirmarRevision(String prestamoId, {bool conDanos = false, String descripcion = ''});
  Future<void> altaMaterial(
      {required String nombre, required String categoria, required String codigo, required String token});
  Future<void> modificarMaterial(String recursoId, {required String nombre, required String categoria});
  Future<void> bajaMaterial(String recursoId);
  Future<void> registrarIncidenciaMaterial(String recursoId, String descripcion, {String? fotoPath});
  String nuevoTokenEtiqueta();
}

abstract interface class ObjetosRepository {
  Stream<List<ObjetoPersonal>> watchMisObjetos();
  String nuevoTokenObjeto();
  /// [token] es null si el objeto se registra sin etiqueta.
  Future<void> registrarObjeto(
      {required String nombre, required String categoria, String? token, String descripcion = ''});
  Future<void> modificarObjeto(
      String objetoId, {required String nombre, required String categoria, String descripcion = ''});
  /// Sustituye la pegatina del objeto por [token], o la desvincula si es null/vacío.
  Future<void> vincularEtiquetaObjeto(String objetoId, String? token);
  Future<void> eliminarObjeto(String objetoId);
  Future<void> marcarPerdido(String objetoId, bool perdido);

  /// Ficha pública mínima (función RPC pública, sin sesión).
  Future<FichaPublica?> fichaPublica(String token);

  /// Aviso al dueño sin revelar el contacto de ninguna de las partes.
  Future<void> avisarDueno(String token, String mensaje);
  Stream<List<ObjetoEncontrado>> watchEncontrados();
  Future<void> publicarEncontrado(
      {required String categoria, required String descripcion, required String lugar});
  Future<void> marcarEntregado(String encontradoId);
}

abstract interface class EstudioRepository {
  Stream<EstadisticasEstudio> watchEstadisticas();
  Stream<List<EntradaRanking>> watchRanking();
  Future<void> registrarSesion(int minutos, {bool pomodoro = false});
  Future<void> iniciarDescansoPomodoro(String reservaId);
  Future<void> terminarDescansoPomodoro(String reservaId);
  Future<RecomendacionesHora?> mejorHora();
  Stream<List<AlertaHueco>> watchMisAlertas();
  Future<void> suscribirAlerta(String zona, Set<Caracteristica> filtros);
  Future<void> cancelarAlerta(String alertaId);
}

abstract interface class GestionRepository {
  Future<void> bloquearPuesto(String recursoId, String motivo, DateTime hasta);
  Future<void> desbloquearPuesto(String recursoId);
  Stream<ResumenOcupacion> watchResumenOcupacion();

  /// Solo para demos: rellena el mapa con ocupación aleatoria anónima.
  Future<void> rellenarMapaDemo();

  /// Horario de la biblioteca en minutos desde medianoche.
  Future<void> setHorario(int aperturaMin, int cierreMin);

  /// Graba o sustituye la etiqueta de un puesto, sala o material: el token
  /// anterior deja de funcionar.
  Future<void> vincularEtiqueta(String recursoId, String token);
}

/// Todo el backend: lo implementan FakeBackend (memoria) y SupabaseBackend.
abstract interface class Backend
    implements
        AuthRepository,
        AjustesRepository,
        AvisosRepository,
        InicioRepository,
        EtiquetasRepository,
        PuestosRepository,
        IncidenciasRepository,
        SalasRepository,
        MaterialRepository,
        ObjetosRepository,
        EstudioRepository,
        GestionRepository {
  /// Reloj con el que la app pinta las cuentas atrás.
  DateTime Function() get reloj;

  /// Pausa o reanuda el refresco periódico cuando la app pasa a segundo plano.
  void setEnPrimerPlano(bool activo);

  void dispose();
}
