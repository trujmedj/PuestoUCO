import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// Perfil, privacidad (RGPD) y ajustes de la demo.
class PerfilScreen extends ConsumerWidget {
  const PerfilScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(sesionProvider).valueOrNull;
    final ajustes = ref.watch(ajustesActualesProvider);
    final strikes = ref.watch(strikesProvider).valueOrNull ?? const [];
    final ahora = ref.watch(ticMinutoProvider).valueOrNull ?? DateTime.now();
    final auth = ref.read(authRepositoryProvider);
    final ajustesRepo = ref.read(ajustesRepositoryProvider);
    if (perfil == null) return const Scaffold(body: Center(child: CircularProgressIndicator()));

    return Scaffold(
      appBar: const BarraPuesto(titulo: 'Perfil', subtitulo: 'Tu cuenta y privacidad'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          Tarjeta(
            child: Row(
              children: [
                CircleAvatar(
                  radius: 28,
                  backgroundColor: AppColors.verdeCampus,
                  child: Text(perfil.iniciales,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 18)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(perfil.nombre, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      Text(perfil.email, style: const TextStyle(color: AppColors.grisPizarra)),
                      const SizedBox(height: 4),
                      ChipEstado(
                        texto: perfil.esPersonal ? 'Personal de biblioteca' : 'Estudiante',
                        color: AppColors.azulTinta,
                        icono: perfil.esPersonal ? Icons.badge_outlined : Icons.school_outlined,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!perfil.esPersonal) ...[
            const SizedBox(height: 12),
            CajaInfo(
              texto: perfil.penalizado(ahora)
                  ? 'Reservas bloqueadas hasta el ${fechaHora(perfil.bloqueadoHasta!)} por acumular no-shows.'
                  : 'Strikes vigentes: ${strikes.length}. Con 3 no-shows en 14 días se bloquean las reservas 48 h.',
              icono: perfil.penalizado(ahora) ? Icons.block : Icons.verified_outlined,
              color: perfil.penalizado(ahora) ? AppColors.rojoOcupado : AppColors.verdeCampus,
            ),
          ],
          const TituloSeccion('Cuenta'),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.notifications_none),
                  title: const Text('Avisos'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/perfil/avisos'),
                ),
                if (!perfil.esPersonal)
                  SwitchListTile(
                    secondary: const Icon(Icons.leaderboard_outlined),
                    title: const Text('Aparecer en el ranking'),
                    value: perfil.rankingVisible,
                    onChanged: auth.setRankingVisible,
                  ),
                ListTile(
                  leading: const Icon(Icons.privacy_tip_outlined),
                  title: const Text('Política de privacidad'),
                  onTap: () => _privacidad(context),
                ),
              ],
            ),
          ),
          const TituloSeccion('Demostración'),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.fast_forward_outlined),
                  title: const Text('Modo demo'),
                  subtitle: const Text('Check-in 1 min, pausa 2 min, préstamo 3 min'),
                  value: ajustes.modoDemo,
                  onChanged: ajustesRepo.setModoDemo,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.wifi),
                  title: const Text('Conectado a la red de la universidad'),
                  subtitle: const Text('Desactívalo para probar el rechazo del check-in'),
                  value: ajustes.enRedUniversidad,
                  onChanged: ajustesRepo.setEnRedUniversidad,
                ),
                if (perfil.esPersonal)
                  ListTile(
                    leading: const Icon(Icons.grid_view_outlined),
                    title: const Text('Rellenar el mapa para la demo'),
                    subtitle: const Text('Ocupación aleatoria anónima en los puestos'),
                    onTap: () => ejecutar(context, () => ref.read(gestionRepositoryProvider).rellenarMapaDemo(),
                        exito: 'Mapa rellenado.'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: auth.cerrarSesion,
            icon: const Icon(Icons.logout),
            label: const Text('Cerrar sesión'),
          ),
          const SizedBox(height: 10),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.rojoOcupado),
            onPressed: () async {
              final si = await confirmar(context,
                  titulo: '¿Eliminar tu cuenta?',
                  texto: 'Se borrarán tus datos personales, objetos y alertas. Esta acción no se puede deshacer.',
                  si: 'Eliminar',
                  peligroso: true);
              if (si) await auth.eliminarCuenta();
            },
            child: const Text('Eliminar mi cuenta (derecho de supresión)'),
          ),
        ],
      ),
    );
  }

  void _privacidad(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Privacidad'),
        content: const SingleChildScrollView(
          child: Text(
            'PuestoUCO trata tu nombre, correo institucional y el uso que haces de los recursos para gestionar las reservas '
            '(RGPD y LOPDGDD).\n\n'
            '• El mapa solo muestra el estado de cada puesto, nunca quién lo ocupa.\n'
            '• Las estadísticas usan identificadores seudonimizados.\n'
            '• Quien encuentra tu objeto no ve tus datos ni tú los suyos.\n'
            '• Puedes eliminar tu cuenta en cualquier momento desde el perfil.',
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Entendido'))],
      ),
    );
  }
}
