import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errores.dart';
import '../../domain/modelos.dart';
import '../../providers.dart';
import '../../services/notificaciones_service.dart';

enum FasePomodoro { inactivo, estudio, descanso }

class PomodoroEstado {
  const PomodoroEstado({
    this.fase = FasePomodoro.inactivo,
    this.bloque = 0,
    this.fin,
    this.restanteEnPausa,
    this.reservaId,
    this.total = Duration.zero,
  });

  static const bloques = 4;

  final FasePomodoro fase;
  final int bloque;
  final DateTime? fin;
  final Duration? restanteEnPausa;
  final String? reservaId;
  final Duration total;

  bool get activo => fase != FasePomodoro.inactivo;
  bool get enPausa => restanteEnPausa != null;

  Duration restante(DateTime ahora) {
    if (restanteEnPausa != null) return restanteEnPausa!;
    if (fin == null) return Duration.zero;
    final d = fin!.difference(ahora);
    return d.isNegative ? Duration.zero : d;
  }

  double progreso(DateTime ahora) {
    if (total.inSeconds == 0) return 0;
    return 1 - restante(ahora).inSeconds / total.inSeconds;
  }
}

/// CU-29 IniciarPomodoro: bloques de estudio; el descanso pausa el puesto
/// automáticamente sin contar como pausa del día (RF-33).
class PomodoroControlador extends Notifier<PomodoroEstado> {
  Timer? _timer;
  bool _cambiando = false;

  @override
  PomodoroEstado build() {
    ref.onDispose(() => _timer?.cancel());
    return const PomodoroEstado();
  }

  DateTime get _ahora => ref.read(relojProvider)();

  Future<void> iniciar() async {
    final reserva = await ref.read(puestosRepositoryProvider).watchMiReservaPuesto().first;
    if (reserva == null || reserva.estado != EstadoReserva.ocupado) {
      throw const AppException(
          'POMODORO', 'Necesitas un puesto ocupado (haz check-in en tu puesto) para usar el pomodoro.');
    }
    _empezarFase(FasePomodoro.estudio, 1, reserva.id);
  }

  void _empezarFase(FasePomodoro fase, int bloque, String? reservaId) {
    final a = ref.read(ajustesActualesProvider);
    final duracion = fase == FasePomodoro.estudio ? a.pomodoroEstudio : a.pomodoroDescanso;
    state = PomodoroEstado(
      fase: fase,
      bloque: bloque,
      fin: _ahora.add(duracion),
      reservaId: reservaId,
      total: duracion,
    );
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _comprobar());
    _programarAviso();
  }

  /// Notificación del sistema al terminar la fase en curso: llega aunque la
  /// app esté en segundo plano o con la pantalla apagada.
  void _programarAviso() {
    final s = state;
    final fin = s.fin;
    if (!s.activo || s.enPausa || fin == null) return;
    final a = ref.read(ajustesActualesProvider);
    final String titulo;
    final String cuerpo;
    if (s.fase == FasePomodoro.estudio) {
      titulo = '¡Descanso! Bloque ${s.bloque} de ${PomodoroEstado.bloques} terminado';
      cuerpo = 'Tu puesto se pausa ${a.pomodoroDescanso.inMinutes} min sin gastar pausas del día.';
    } else if (s.bloque >= PomodoroEstado.bloques) {
      titulo = '¡Pomodoro completado!';
      cuerpo = 'Has terminado los ${PomodoroEstado.bloques} bloques. Tu puesto vuelve a estar ocupado.';
    } else {
      titulo = 'Vuelve al estudio';
      cuerpo = 'Empieza el bloque ${s.bloque + 1} de ${PomodoroEstado.bloques}.';
    }
    ref.read(notificacionesProvider).programar(
          id: IdNotificacion.pomodoro,
          cuando: fin,
          titulo: titulo,
          cuerpo: cuerpo,
        );
  }

  void _cancelarAviso() => ref.read(notificacionesProvider).cancelar(IdNotificacion.pomodoro);

  Future<void> _comprobar() async {
    final s = state;
    if (_cambiando || s.enPausa || s.fin == null) return;
    if (_ahora.isBefore(s.fin!)) return;
    _cambiando = true;
    try {
      await _finDeFase(s);
    } finally {
      _cambiando = false;
    }
  }

  Future<void> _finDeFase(PomodoroEstado s) async {
    final estudio = ref.read(estudioRepositoryProvider);
    HapticFeedback.heavyImpact();
    if (s.fase == FasePomodoro.estudio) {
      await estudio.registrarSesion(s.total.inMinutes, pomodoro: true);
      if (s.reservaId != null) {
        try {
          await estudio.iniciarDescansoPomodoro(s.reservaId!);
        } catch (_) {
          // Si el puesto ya no está ocupado, el descanso sigue solo en el cronómetro.
        }
      }
      _empezarFase(FasePomodoro.descanso, s.bloque, s.reservaId);
    } else {
      if (s.reservaId != null) {
        try {
          await estudio.terminarDescansoPomodoro(s.reservaId!);
        } catch (_) {}
      }
      if (s.bloque >= PomodoroEstado.bloques) {
        _timer?.cancel();
        _cancelarAviso();
        state = const PomodoroEstado();
      } else {
        _empezarFase(FasePomodoro.estudio, s.bloque + 1, s.reservaId);
      }
    }
  }

  void pausarOReanudar() {
    final s = state;
    if (!s.activo) return;
    if (s.enPausa) {
      state = PomodoroEstado(
        fase: s.fase,
        bloque: s.bloque,
        fin: _ahora.add(s.restanteEnPausa!),
        reservaId: s.reservaId,
        total: s.total,
      );
      _programarAviso();
    } else {
      _cancelarAviso();
      state = PomodoroEstado(
        fase: s.fase,
        bloque: s.bloque,
        fin: s.fin,
        restanteEnPausa: s.restante(_ahora),
        reservaId: s.reservaId,
        total: s.total,
      );
    }
  }

  Future<void> terminar() async {
    final s = state;
    _timer?.cancel();
    _cancelarAviso();
    state = const PomodoroEstado();
    final estudio = ref.read(estudioRepositoryProvider);
    if (s.fase == FasePomodoro.estudio) {
      final hechos = (s.total - s.restante(_ahora)).inMinutes;
      await estudio.registrarSesion(hechos, pomodoro: true);
    } else if (s.fase == FasePomodoro.descanso && s.reservaId != null) {
      try {
        await estudio.terminarDescansoPomodoro(s.reservaId!);
      } catch (_) {}
    }
  }
}

final pomodoroProvider = NotifierProvider<PomodoroControlador, PomodoroEstado>(PomodoroControlador.new);
