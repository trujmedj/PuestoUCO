import 'dart:async';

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

Stream<DateTime> _relojPeriodico(DateTime Function() reloj, Duration periodo, {bool alinearMinuto = false}) {
  late final StreamController<DateTime> c;
  Timer? inicial;
  Timer? periodico;
  c = StreamController<DateTime>(
    onListen: () {
      final ahora = reloj();
      c.add(ahora);
      if (alinearMinuto) {
        final msHastaMinuto = (60 - ahora.second) * 1000 - ahora.millisecond;
        inicial = Timer(Duration(milliseconds: msHastaMinuto > 0 ? msHastaMinuto : 60000), () {
          if (c.isClosed) return;
          c.add(reloj());
          periodico = Timer.periodic(periodo, (_) {
            if (!c.isClosed) c.add(reloj());
          });
        });
      } else {
        periodico = Timer.periodic(periodo, (_) {
          if (!c.isClosed) c.add(reloj());
        });
      }
    },
    onCancel: () {
      inicial?.cancel();
      periodico?.cancel();
    },
  );
  return c.stream;
}

/// Tic cada segundo para las cuentas atrás activas (se detiene cuando ningún
/// widget visible lo observa).
final ticProvider = StreamProvider.autoDispose<DateTime>((ref) {
  final reloj = ref.watch(relojProvider);
  return _relojPeriodico(reloj, const Duration(seconds: 1));
});

/// Tic cada minuto para vistas que solo muestran horas/minutos o comprueban
/// ventanas de tiempo sin segundos.
final ticMinutoProvider = StreamProvider.autoDispose<DateTime>((ref) {
  final reloj = ref.watch(relojProvider);
  return _relojPeriodico(reloj, const Duration(minutes: 1), alinearMinuto: true);
});

// ---------------------------------------------------------------------------
// Datos en vivo (equivalen a suscripciones Realtime).
// ---------------------------------------------------------------------------

final sesionProvider = StreamProvider<Perfil?>((ref) => ref.watch(authRepositoryProvider).watchSesion());

final recuperacionPendienteProvider =
    StreamProvider<bool>((ref) => ref.watch(authRepositoryProvider).watchRecuperacionPendiente());

final usuariosDemoProvider =
    FutureProvider.autoDispose<List<UsuarioDemo>>((ref) => ref.watch(authRepositoryProvider).usuariosDemo());

/// Identificador del usuario con sesión activa (sirve para reiniciar los
/// streams al cambiar de cuenta o cerrar sesión).
final _uidSesionProvider = Provider<String?>((ref) => ref.watch(sesionProvider).valueOrNull?.id);

final ajustesProvider = StreamProvider<Ajustes>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(ajustesRepositoryProvider).watchAjustes();
});

/// Ajustes con valor por defecto mientras carga.
final ajustesActualesProvider = Provider<Ajustes>((ref) =>
    ref.watch(ajustesProvider).valueOrNull ?? ref.watch(ajustesRepositoryProvider).ajustesActuales);

final avisosProvider = StreamProvider<List<Aviso>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(avisosRepositoryProvider).watchAvisos();
});

final resumenInicioProvider = StreamProvider.autoDispose<ResumenInicio>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(inicioRepositoryProvider).watchResumenInicio();
});

final zonasProvider = FutureProvider<List<String>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(puestosRepositoryProvider).zonas();
});

final puestosZonaProvider = StreamProvider.autoDispose.family<List<PuestoVista>, String>((ref, zona) {
  ref.watch(_uidSesionProvider);
  return ref.watch(puestosRepositoryProvider).watchPuestos(zona);
});

final miReservaPuestoProvider = StreamProvider<Reserva?>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(puestosRepositoryProvider).watchMiReservaPuesto();
});

final historialProvider = StreamProvider.autoDispose<List<Reserva>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(puestosRepositoryProvider).watchHistorial();
});

final strikesProvider = StreamProvider.autoDispose<List<Strike>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(puestosRepositoryProvider).watchStrikes();
});

final recursoProvider =
    FutureProvider.family<Recurso, String>((ref, id) => ref.watch(puestosRepositoryProvider).recurso(id));

final salasProvider = StreamProvider.autoDispose<List<SalaVista>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(salasRepositoryProvider).watchSalas();
});

final misReservasSalaProvider = StreamProvider.autoDispose<List<ReservaSalaVista>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(salasRepositoryProvider).watchMisReservasSala();
});

final catalogoProvider = StreamProvider.autoDispose<List<MaterialVista>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(materialRepositoryProvider).watchCatalogo();
});

final misPrestamosProvider = StreamProvider.autoDispose<List<PrestamoVista>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(materialRepositoryProvider).watchMisPrestamos();
});

final devolucionesPendientesProvider = StreamProvider.autoDispose<List<PrestamoVista>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(materialRepositoryProvider).watchDevolucionesPendientes();
});

final misObjetosProvider = StreamProvider.autoDispose<List<ObjetoPersonal>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(objetosRepositoryProvider).watchMisObjetos();
});

final encontradosProvider = StreamProvider.autoDispose<List<ObjetoEncontrado>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(objetosRepositoryProvider).watchEncontrados();
});

final estadisticasProvider = StreamProvider.autoDispose<EstadisticasEstudio>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(estudioRepositoryProvider).watchEstadisticas();
});

final rankingProvider = StreamProvider.autoDispose<List<EntradaRanking>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(estudioRepositoryProvider).watchRanking();
});

final misAlertasProvider = StreamProvider.autoDispose<List<AlertaHueco>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(estudioRepositoryProvider).watchMisAlertas();
});

final mejorHoraProvider =
    FutureProvider.autoDispose<RecomendacionesHora?>((ref) => ref.watch(estudioRepositoryProvider).mejorHora());

final incidenciasAbiertasProvider = StreamProvider.autoDispose<List<IncidenciaVista>>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(incidenciasRepositoryProvider).watchIncidenciasAbiertas();
});

/// Incidencias abiertas de un recurso concreto, para mostrar su detalle en el
/// mapa y al escanear la etiqueta (las ven estudiantes y personal).
final incidenciasRecursoProvider = FutureProvider.autoDispose.family<List<Incidencia>, String>((ref, recursoId) {
  ref.watch(_uidSesionProvider);
  return ref.watch(incidenciasRepositoryProvider).incidenciasAbiertas(recursoId);
});

final resumenOcupacionProvider = StreamProvider.autoDispose<ResumenOcupacion>((ref) {
  ref.watch(_uidSesionProvider);
  return ref.watch(gestionRepositoryProvider).watchResumenOcupacion();
});
