import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/ajustes.dart';
import 'data/fake/fake_backend.dart';
import 'data/repositorios.dart';
import 'domain/modelos.dart';
import 'services/nfc_service.dart';
import 'services/notificaciones_service.dart';

// ---------------------------------------------------------------------------
// Inyección de dependencias. Para pasar a Supabase basta con cambiar los
// providers de repositorio por las implementaciones reales.
// ---------------------------------------------------------------------------

/// Por defecto, el backend simulado. main.dart lo sustituye por
/// SupabaseBackend cuando AppConfig.usarSupabase es true.
final backendProvider = Provider<Backend>((ref) {
  final backend = FakeBackend.conDatosDemo();
  ref.onDispose(backend.dispose);
  return backend;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) => ref.watch(backendProvider));
final ajustesRepositoryProvider = Provider<AjustesRepository>((ref) => ref.watch(backendProvider));
final avisosRepositoryProvider = Provider<AvisosRepository>((ref) => ref.watch(backendProvider));
final inicioRepositoryProvider = Provider<InicioRepository>((ref) => ref.watch(backendProvider));
final etiquetasRepositoryProvider = Provider<EtiquetasRepository>((ref) => ref.watch(backendProvider));
final puestosRepositoryProvider = Provider<PuestosRepository>((ref) => ref.watch(backendProvider));
final incidenciasRepositoryProvider = Provider<IncidenciasRepository>((ref) => ref.watch(backendProvider));
final salasRepositoryProvider = Provider<SalasRepository>((ref) => ref.watch(backendProvider));
final materialRepositoryProvider = Provider<MaterialRepository>((ref) => ref.watch(backendProvider));
final objetosRepositoryProvider = Provider<ObjetosRepository>((ref) => ref.watch(backendProvider));
final estudioRepositoryProvider = Provider<EstudioRepository>((ref) => ref.watch(backendProvider));
final gestionRepositoryProvider = Provider<GestionRepository>((ref) => ref.watch(backendProvider));

final nfcServiceProvider = Provider<NfcService>((ref) => NfcManagerService());

/// main.dart lo sustituye por NotificacionesLocales ya iniciado.
final notificacionesProvider = Provider<NotificacionesService>((ref) => NotificacionesEnMemoria());

/// Reloj del servidor. En la app real el servidor decide los vencimientos;
/// el cliente solo pinta la cuenta atrás.
final relojProvider = Provider<DateTime Function()>((ref) => ref.watch(backendProvider).reloj);

/// Tic cada segundo para las cuentas atrás.
final ticProvider = StreamProvider<DateTime>((ref) async* {
  final reloj = ref.watch(relojProvider);
  yield reloj();
  yield* Stream<DateTime>.periodic(const Duration(seconds: 1), (_) => reloj());
});

// ---------------------------------------------------------------------------
// Datos en vivo (equivalen a suscripciones Realtime).
// ---------------------------------------------------------------------------

final sesionProvider = StreamProvider<Perfil?>((ref) => ref.watch(authRepositoryProvider).watchSesion());

final ajustesProvider = StreamProvider<Ajustes>((ref) => ref.watch(ajustesRepositoryProvider).watchAjustes());

/// Ajustes con valor por defecto mientras carga.
final ajustesActualesProvider = Provider<Ajustes>((ref) =>
    ref.watch(ajustesProvider).valueOrNull ?? ref.watch(ajustesRepositoryProvider).ajustesActuales);

final avisosProvider = StreamProvider<List<Aviso>>((ref) => ref.watch(avisosRepositoryProvider).watchAvisos());

final resumenInicioProvider =
    StreamProvider<ResumenInicio>((ref) => ref.watch(inicioRepositoryProvider).watchResumenInicio());

final zonasProvider = FutureProvider<List<String>>((ref) => ref.watch(puestosRepositoryProvider).zonas());

final puestosZonaProvider = StreamProvider.family<List<PuestoVista>, String>(
    (ref, zona) => ref.watch(puestosRepositoryProvider).watchPuestos(zona));

final miReservaPuestoProvider =
    StreamProvider<Reserva?>((ref) => ref.watch(puestosRepositoryProvider).watchMiReservaPuesto());

final historialProvider =
    StreamProvider<List<Reserva>>((ref) => ref.watch(puestosRepositoryProvider).watchHistorial());

final strikesProvider = StreamProvider<List<Strike>>((ref) => ref.watch(puestosRepositoryProvider).watchStrikes());

final recursoProvider =
    FutureProvider.family<Recurso, String>((ref, id) => ref.watch(puestosRepositoryProvider).recurso(id));

final salasProvider = StreamProvider<List<SalaVista>>((ref) => ref.watch(salasRepositoryProvider).watchSalas());

final misReservasSalaProvider =
    StreamProvider<List<ReservaSalaVista>>((ref) => ref.watch(salasRepositoryProvider).watchMisReservasSala());

final catalogoProvider =
    StreamProvider<List<MaterialVista>>((ref) => ref.watch(materialRepositoryProvider).watchCatalogo());

final misPrestamosProvider =
    StreamProvider<List<PrestamoVista>>((ref) => ref.watch(materialRepositoryProvider).watchMisPrestamos());

final devolucionesPendientesProvider = StreamProvider<List<PrestamoVista>>(
    (ref) => ref.watch(materialRepositoryProvider).watchDevolucionesPendientes());

final misObjetosProvider =
    StreamProvider<List<ObjetoPersonal>>((ref) => ref.watch(objetosRepositoryProvider).watchMisObjetos());

final encontradosProvider =
    StreamProvider<List<ObjetoEncontrado>>((ref) => ref.watch(objetosRepositoryProvider).watchEncontrados());

final estadisticasProvider =
    StreamProvider<EstadisticasEstudio>((ref) => ref.watch(estudioRepositoryProvider).watchEstadisticas());

final rankingProvider =
    StreamProvider<List<EntradaRanking>>((ref) => ref.watch(estudioRepositoryProvider).watchRanking());

final misAlertasProvider =
    StreamProvider<List<AlertaHueco>>((ref) => ref.watch(estudioRepositoryProvider).watchMisAlertas());

final mejorHoraProvider =
    FutureProvider.autoDispose<RecomendacionesHora?>((ref) => ref.watch(estudioRepositoryProvider).mejorHora());

final incidenciasAbiertasProvider = StreamProvider<List<IncidenciaVista>>(
    (ref) => ref.watch(incidenciasRepositoryProvider).watchIncidenciasAbiertas());

final resumenOcupacionProvider =
    StreamProvider<ResumenOcupacion>((ref) => ref.watch(gestionRepositoryProvider).watchResumenOcupacion());
