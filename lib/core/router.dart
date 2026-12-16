import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'config.dart';

import '../features/auth/login_screen.dart';
import '../features/escanear/escanear_screen.dart';
import '../features/escanear/etiqueta_screen.dart';
import '../features/escanear/incidencia_screen.dart';
import '../features/estudio/estudio_screen.dart';
import '../features/estudio/mejor_hora_screen.dart';
import '../features/gestion/gestion_screen.dart';
import '../features/inicio/inicio_screen.dart';
import '../features/material/catalogo_screen.dart';
import '../features/material/material_detalle_screen.dart';
import '../features/objetos/ficha_publica_screen.dart';
import '../features/objetos/mis_objetos_screen.dart';
import '../features/perfil/avisos_screen.dart';
import '../features/perfil/perfil_screen.dart';
import '../features/puestos/mapa_screen.dart';
import '../features/reservas/mis_reservas_screen.dart';
import '../features/salas/sala_detalle_screen.dart';
import '../features/salas/salas_screen.dart';
import '../providers.dart';
import '../ui/widgets/shell.dart';

final _raiz = GlobalKey<NavigatorState>(debugLabel: 'raiz');

/// Navegación con go_router (apartado 1.4.1). La ruta `/r?t=<token>` es la
/// misma que se graba en las etiquetas, así que un App Link abre directamente
/// el toque inteligente.
final routerProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authRepositoryProvider);
  final refresco = _RefrescoSesion(auth.watchSesion().map((p) => p?.id).distinct());
  ref.onDispose(refresco.dispose);

  return GoRouter(
    navigatorKey: _raiz,
    initialLocation: '/inicio',
    refreshListenable: refresco,
    redirect: (context, state) {
      // Enlaces de GitHub Pages (https://<host>/PuestoUCO/r/?t=...): se quita el
      // prefijo del repositorio para llegar a las rutas de la app.
      final camino = state.uri.path;
      if (camino == AppConfig.prefijoPages || camino.startsWith('${AppConfig.prefijoPages}/')) {
        var resto = camino.substring(AppConfig.prefijoPages.length);
        if (resto.endsWith('/')) resto = resto.substring(0, resto.length - 1);
        if (resto.startsWith('/r')) return state.uri.replace(path: '/r').toString();
        if (resto.startsWith('/auth')) return auth.usuarioActual == null ? '/login' : '/inicio';
        return '/inicio/salas'; // invitaciones (/inv) y cualquier otra página
      }
      final perfil = auth.usuarioActual;
      final ruta = state.matchedLocation;
      final enLogin = ruta == '/login';
      final publica = ruta.startsWith('/ficha');
      if (perfil == null) {
        if (enLogin || publica) return null;
        final destino = state.uri.toString();
        return '/login?siguiente=${Uri.encodeComponent(destino)}';
      }
      if (enLogin) {
        final siguiente = state.uri.queryParameters['siguiente'];
        if (siguiente != null && siguiente.startsWith('/') && !siguiente.startsWith('/login')) {
          return siguiente;
        }
        return '/inicio';
      }
      if (ruta.startsWith('/gestion') && !perfil.esPersonal) return '/inicio';
      // El personal no reserva, no registra sesiones de estudio ni objetos propios.
      if (perfil.esPersonal &&
          (ruta.startsWith('/reservas') ||
              ruta.startsWith('/inicio/objetos') ||
              ruta.startsWith('/inicio/estudio') ||
              ruta.startsWith('/inicio/mejor-hora'))) {
        return '/gestion';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', redirect: (_, __) => '/inicio'),
      GoRoute(path: '/login', builder: (_, __) => const LoginScreen()),
      GoRoute(
        path: '/escanear',
        parentNavigatorKey: _raiz,
        builder: (_, __) => const EscanearScreen(),
      ),
      GoRoute(
        path: '/r',
        parentNavigatorKey: _raiz,
        builder: (_, state) => EtiquetaScreen(token: state.uri.queryParameters['t'] ?? ''),
      ),
      GoRoute(
        path: '/incidencia/:recursoId',
        parentNavigatorKey: _raiz,
        builder: (_, state) => IncidenciaScreen(recursoId: state.pathParameters['recursoId']!),
      ),
      GoRoute(
        path: '/ficha',
        parentNavigatorKey: _raiz,
        builder: (_, state) => FichaPublicaScreen(token: state.uri.queryParameters['t'] ?? ''),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => ShellPrincipal(shell: shell),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/inicio',
              builder: (_, __) => const InicioScreen(),
              routes: [
                GoRoute(path: 'salas', builder: (_, __) => const SalasScreen()),
                GoRoute(
                  path: 'salas/:id',
                  builder: (_, s) => SalaDetalleScreen(salaId: s.pathParameters['id']!),
                ),
                GoRoute(path: 'material', builder: (_, __) => const CatalogoScreen()),
                GoRoute(
                  path: 'material/:id',
                  builder: (_, s) => MaterialDetalleScreen(recursoId: s.pathParameters['id']!),
                ),
                GoRoute(path: 'objetos', builder: (_, __) => const MisObjetosScreen()),
                GoRoute(path: 'estudio', builder: (_, __) => const EstudioScreen()),
                GoRoute(path: 'mejor-hora', builder: (_, __) => const MejorHoraScreen()),
              ],
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/mapa', builder: (_, __) => const MapaScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/reservas', builder: (_, __) => const MisReservasScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(path: '/gestion', builder: (_, __) => const GestionScreen()),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/perfil',
              builder: (_, __) => const PerfilScreen(),
              routes: [GoRoute(path: 'avisos', builder: (_, __) => const AvisosScreen())],
            ),
          ]),
        ],
      ),
    ],
  );
});

class _RefrescoSesion extends ChangeNotifier {
  _RefrescoSesion(Stream<String?> sesion) {
    _sub = sesion.listen((_) => notifyListeners());
  }

  late final StreamSubscription<String?> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
