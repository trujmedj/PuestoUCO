import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config.dart';
import 'core/router.dart';
import 'core/theme.dart';
import 'data/supabase/supabase_backend.dart';
import 'providers.dart';
import 'services/notificaciones_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final notificaciones = NotificacionesLocales();
  await notificaciones.iniciar();
  final overrides = <Override>[notificacionesProvider.overrideWithValue(notificaciones)];
  if (AppConfig.usarSupabase) {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseClave,
      authOptions: const FlutterAuthClientOptions(authFlowType: AuthFlowType.implicit),
    );
    final backend = SupabaseBackend(Supabase.instance.client);
    await backend.iniciar();
    overrides.add(backendProvider.overrideWithValue(backend));
  }

  runApp(ProviderScope(overrides: overrides, child: const PuestoUcoApp()));
}

class PuestoUcoApp extends ConsumerStatefulWidget {
  const PuestoUcoApp({super.key});

  @override
  ConsumerState<PuestoUcoApp> createState() => _PuestoUcoAppState();
}

class _PuestoUcoAppState extends ConsumerState<PuestoUcoApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final backend = ref.read(backendProvider);
    if (state == AppLifecycleState.resumed) {
      backend.setEnPrimerPlano(true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      backend.setEnPrimerPlano(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    return MaterialApp.router(
      title: 'PuestoUCO',
      debugShowCheckedModeBanner: false,
      theme: construirTema(),
      routerConfig: router,
    );
  }
}
