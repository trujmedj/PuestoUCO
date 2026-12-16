import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';
import 'pomodoro.dart';

/// Mi estudio (mockup 10): pomodoro, racha, horas, insignias, ranking y alertas.
class EstudioScreen extends ConsumerWidget {
  const EstudioScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(estadisticasProvider);
    return Scaffold(
      appBar: BarraPuesto(
        titulo: 'Mi estudio',
        subtitulo: 'Pomodoro, rachas e insignias',
        acciones: [
          IconButton(
            tooltip: '¿Cuándo voy?',
            onPressed: () => context.go('/inicio/mejor-hora'),
            icon: const Icon(Icons.insights_outlined),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: [
          const _TarjetaPomodoro(),
          const SizedBox(height: 12),
          Asincrono<EstadisticasEstudio>(
            valor: stats,
            builder: (s) => s.sesiones == 0
                ? const Tarjeta(
                    child: Vacio(icono: Icons.menu_book_outlined, texto: 'Haz check-in en un puesto para empezar a sumar horas.'))
                : _Estadisticas(s: s),
          ),
          const _Ranking(),
          const _Alertas(),
        ],
      ),
    );
  }
}

class _TarjetaPomodoro extends ConsumerWidget {
  const _TarjetaPomodoro();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(pomodoroProvider);
    final ctrl = ref.read(pomodoroProvider.notifier);
    final ahora = p.activo ? (ref.watch(ticProvider).valueOrNull ?? DateTime.now()) : ref.read(relojProvider)();
    final descanso = p.fase == FasePomodoro.descanso;
    final color = descanso ? AppColors.azulTinta : AppColors.verdeCampus;

    return Tarjeta(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          SizedBox(
            width: 180,
            height: 180,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.expand(
                  child: CircularProgressIndicator(
                    value: p.activo ? 1.0 - p.progreso(ahora) : 1.0,
                    strokeWidth: 12,
                    color: color,
                    backgroundColor: color.withAlpha(36),
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      p.activo ? cuentaAtras(p.restante(ahora)) : '--:--',
                      style: TextStyle(fontSize: 38, fontWeight: FontWeight.w800, color: color),
                    ),
                    Text(
                      !p.activo
                          ? 'Listo para empezar'
                          : descanso
                              ? 'Descanso · bloque ${p.bloque} de ${PomodoroEstado.bloques}'
                              : 'Bloque ${p.bloque} de ${PomodoroEstado.bloques}',
                      style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Al empezar el descanso, tu puesto se pausa solo sin gastar pausas del día.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: AppColors.grisPizarra),
          ),
          const SizedBox(height: 14),
          if (!p.activo)
            FilledButton.icon(
              onPressed: () => ejecutar(context, ctrl.iniciar, exito: '¡A por ello! Primer bloque en marcha.'),
              icon: const Icon(Icons.play_arrow),
              label: const Text('Iniciar pomodoro'),
            )
          else
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: ctrl.pausarOReanudar,
                    icon: Icon(p.enPausa ? Icons.play_arrow : Icons.pause),
                    label: Text(p.enPausa ? 'Seguir' : 'Pausar'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => ejecutar(context, ctrl.terminar, exito: 'Pomodoro terminado.'),
                    icon: const Icon(Icons.close),
                    label: const Text('Terminar'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Estadisticas extends StatelessWidget {
  const _Estadisticas({required this.s});

  final EstadisticasEstudio s;

  @override
  Widget build(BuildContext context) {
    final maximo = s.minutosPorDia.fold<int>(1, (a, b) => b > a ? b : a);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: _Dato(
                icono: Icons.local_fire_department_outlined,
                color: AppColors.ambarAviso,
                valor: '${s.rachaDias} días',
                texto: 'Racha actual',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Dato(
                icono: Icons.schedule,
                color: AppColors.verdeCampus,
                valor: duracionTexto(Duration(minutes: s.minutosSemana)),
                texto: 'Esta semana',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Tarjeta(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Horas por día', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              SizedBox(
                height: 110,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < 7; i++)
                      Expanded(
                        child: Semantics(
                          label: '${diasSemanaCortos[i]}: ${duracionTexto(Duration(minutes: s.minutosPorDia[i]))}',
                          excludeSemantics: true,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                height: 80 * s.minutosPorDia[i] / maximo + 2,
                                margin: const EdgeInsets.symmetric(horizontal: 6),
                                decoration: BoxDecoration(
                                  color: i == DateTime.now().weekday - 1
                                      ? AppColors.verdeCampus
                                      : AppColors.verdeCampus.withAlpha(110),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(diasSemanaCortos[i], style: const TextStyle(fontSize: 11, color: AppColors.grisPizarra)),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Tarjeta(
          child: Row(
            children: [
              const Icon(Icons.military_tech_outlined, color: AppColors.azulTinta),
              const SizedBox(width: 8),
              const Text('Insignias', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(width: 12),
              Expanded(
                child: s.insignias.isEmpty
                    ? const Text('Aún ninguna', style: TextStyle(color: AppColors.grisPizarra))
                    : Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (var i = 0; i < s.insignias.length; i++)
                            ChipEstado(
                              texto: s.insignias[i],
                              color: i.isEven ? AppColors.verdeCampus : AppColors.ambarAviso,
                              icono: Icons.star_outline,
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({required this.icono, required this.color, required this.valor, required this.texto});

  final IconData icono;
  final Color color;
  final String valor;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      child: Row(
        children: [
          Icon(icono, color: color == AppColors.ambarAviso ? AppColors.ambarTexto : color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(valor, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                Text(texto, style: const TextStyle(fontSize: 12, color: AppColors.grisPizarra)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Ranking extends ConsumerWidget {
  const _Ranking();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfil = ref.watch(sesionProvider).valueOrNull;
    final ranking = ref.watch(rankingProvider).valueOrNull ?? const [];
    final visible = perfil?.rankingVisible ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TituloSeccion(
          'Ranking semanal (opcional)',
          accion: Switch(
            value: visible,
            onChanged: (v) => ref.read(authRepositoryProvider).setRankingVisible(v),
          ),
        ),
        if (!visible)
          const CajaInfo(texto: 'Activa el interruptor para aparecer en el ranking y verlo.')
        else
          Card(
            child: Column(
              children: [
                for (var i = 0; i < ranking.length; i++)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: ranking[i].soyYo ? AppColors.verdeCampus : AppColors.grisPapel,
                      child: Text('${i + 1}',
                          style: TextStyle(fontSize: 12, color: ranking[i].soyYo ? Colors.white : AppColors.azulTinta)),
                    ),
                    title: Text(ranking[i].nombre + (ranking[i].soyYo ? ' (tú)' : ''),
                        style: TextStyle(fontWeight: ranking[i].soyYo ? FontWeight.w700 : null)),
                    trailing: Text(duracionTexto(Duration(minutes: ranking[i].minutos))),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Alertas extends ConsumerWidget {
  const _Alertas();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alertas = ref.watch(misAlertasProvider).valueOrNull ?? const [];
    if (alertas.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TituloSeccion('Alertas de hueco activas'),
        Card(
          child: Column(
            children: [
              for (final a in alertas)
                ListTile(
                  leading: const Icon(Icons.notifications_active_outlined, color: AppColors.verdeCampus),
                  title: Text('Zona ${a.zona}${a.filtros.isEmpty ? '' : ' · ${textoCaracteristicas(a.filtros)}'}'),
                  subtitle: Text('Válida hasta las ${hhmm(a.hasta)}'),
                  trailing: IconButton(
                    tooltip: 'Cancelar alerta',
                    icon: const Icon(Icons.close),
                    onPressed: () => ref.read(estudioRepositoryProvider).cancelarAlerta(a.id),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
