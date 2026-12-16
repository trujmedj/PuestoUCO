import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errores.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';

/// Barra superior azul con título y subtítulo (como en los mockups).
class BarraPuesto extends StatelessWidget implements PreferredSizeWidget {
  const BarraPuesto({
    super.key,
    required this.titulo,
    this.subtitulo,
    this.acciones = const [],
    this.inicio,
    this.abajo,
  });

  final String titulo;
  final String? subtitulo;
  final List<Widget> acciones;
  final Widget? inicio;
  final PreferredSizeWidget? abajo;

  @override
  Size get preferredSize => Size.fromHeight(64 + (abajo?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return AppBar(
      toolbarHeight: 64,
      leading: inicio,
      titleSpacing: inicio == null ? 16 : 0,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(titulo, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 19)),
          if (subtitulo != null)
            Text(subtitulo!, style: const TextStyle(fontSize: 12.5, color: Colors.white70)),
        ],
      ),
      actions: [...acciones, const SizedBox(width: 8)],
      bottom: abajo,
    );
  }
}

class Tarjeta extends StatelessWidget {
  const Tarjeta({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.onTap, this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Caja informativa de color suave con icono (avisos, explicaciones).
class CajaInfo extends StatelessWidget {
  const CajaInfo({super.key, required this.texto, this.icono = Icons.info_outline, this.color = AppColors.azulTinta});

  final String texto;
  final IconData icono;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 20, color: color == AppColors.ambarAviso ? AppColors.ambarTexto : color),
          const SizedBox(width: 10),
          Expanded(child: Text(texto, style: const TextStyle(fontSize: 13.5, height: 1.35))),
        ],
      ),
    );
  }
}

class TituloSeccion extends StatelessWidget {
  const TituloSeccion(this.texto, {super.key, this.accion});

  final String texto;
  final Widget? accion;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(texto,
                style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: AppColors.azulTinta)),
          ),
          if (accion != null) accion!,
        ],
      ),
    );
  }
}

class Vacio extends StatelessWidget {
  const Vacio({super.key, required this.icono, required this.texto});

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 24),
      child: Column(
        children: [
          Icon(icono, size: 44, color: AppColors.grisPizarra.withAlpha(120)),
          const SizedBox(height: 10),
          Text(texto, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.grisPizarra)),
        ],
      ),
    );
  }
}

/// Pinta un AsyncValue con estados de carga y error coherentes.
class Asincrono<T> extends StatelessWidget {
  const Asincrono({super.key, required this.valor, required this.builder, this.cargando, this.error});

  final AsyncValue<T> valor;
  final Widget Function(T datos) builder;
  final Widget? cargando;

  /// Vista de error propia; por defecto se muestra el mensaje centrado.
  final Widget Function(Object error)? error;

  @override
  Widget build(BuildContext context) {
    return valor.when(
      data: builder,
      loading: () =>
          cargando ?? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
      error: (e, _) => error != null
          ? error!(e)
          : Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: Text(mensajeDeError(e), textAlign: TextAlign.center)),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Chips de estado: color + icono + texto, nunca solo color (accesibilidad).
// ---------------------------------------------------------------------------

class ChipEstado extends StatelessWidget {
  const ChipEstado({super.key, required this.texto, required this.color, required this.icono});

  final String texto;
  final Color color;
  final IconData icono;

  @override
  Widget build(BuildContext context) {
    final textoColor = color == AppColors.ambarAviso ? AppColors.ambarTexto : color;
    return Semantics(
      label: 'Estado: $texto',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: color.withAlpha(36),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: color.withAlpha(90)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icono, size: 14, color: textoColor),
            const SizedBox(width: 4),
            Text(texto, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textoColor)),
          ],
        ),
      ),
    );
  }
}

Color colorEstado(EstadoRecurso e) => switch (e) {
      EstadoRecurso.libre => AppColors.verdeCampus,
      EstadoRecurso.reservado => AppColors.ambarAviso,
      EstadoRecurso.ocupado => AppColors.rojoOcupado,
      EstadoRecurso.pausado => AppColors.azulTinta,
      EstadoRecurso.bloqueado => AppColors.grisPizarra,
    };

IconData iconoEstado(EstadoRecurso e) => switch (e) {
      EstadoRecurso.libre => Icons.check_circle_outline,
      EstadoRecurso.reservado => Icons.schedule,
      EstadoRecurso.ocupado => Icons.person_outline,
      EstadoRecurso.pausado => Icons.pause_circle_outline,
      EstadoRecurso.bloqueado => Icons.block,
    };

ChipEstado chipRecurso(EstadoRecurso e, {String? texto}) =>
    ChipEstado(texto: texto ?? textoEstadoRecurso(e), color: colorEstado(e), icono: iconoEstado(e));

Color colorMaterial(EstadoMaterial e) => switch (e) {
      EstadoMaterial.disponible => AppColors.verdeCampus,
      EstadoMaterial.reservado => AppColors.ambarAviso,
      EstadoMaterial.prestado => AppColors.azulTinta,
      EstadoMaterial.retrasado => AppColors.rojoOcupado,
      EstadoMaterial.mantenimiento => AppColors.grisPizarra,
    };

IconData iconoMaterialEstado(EstadoMaterial e) => switch (e) {
      EstadoMaterial.disponible => Icons.check_circle_outline,
      EstadoMaterial.reservado => Icons.schedule,
      EstadoMaterial.prestado => Icons.swap_horiz,
      EstadoMaterial.retrasado => Icons.warning_amber_rounded,
      EstadoMaterial.mantenimiento => Icons.build_outlined,
    };

ChipEstado chipMaterial(EstadoMaterial e) =>
    ChipEstado(texto: textoEstadoMaterial(e), color: colorMaterial(e), icono: iconoMaterialEstado(e));

IconData iconoCategoria(String categoria) => switch (categoria) {
      'portatiles' || 'portatil' => Icons.laptop_outlined,
      'calculadoras' => Icons.calculate_outlined,
      'auriculares' => Icons.headphones_outlined,
      'cargadores' => Icons.power_outlined,
      'cables' => Icons.cable_outlined,
      'mochila' => Icons.backpack_outlined,
      'llaves' => Icons.key_outlined,
      'botella' => Icons.water_drop_outlined,
      'estuche' => Icons.edit_outlined,
      'cartera' => Icons.account_balance_wallet_outlined,
      _ => Icons.sell_outlined,
    };

IconData iconoIncidencia(TipoIncidencia t) => switch (t) {
      TipoIncidencia.enchufe => Icons.power_outlined,
      TipoIncidencia.silla => Icons.chair_outlined,
      TipoIncidencia.mesa => Icons.table_restaurant_outlined,
      TipoIncidencia.luz => Icons.lightbulb_outline,
      TipoIncidencia.limpieza => Icons.cleaning_services_outlined,
      TipoIncidencia.otro => Icons.add,
      TipoIncidencia.material => Icons.build_outlined,
    };

/// Icono del logotipo oficial de PuestoUCO (especificación, portada y fig. 3):
/// círculo Verde Campus con silueta de silla blanca y tres ondas NFC Azul Tinta.
class LogoPuesto extends StatelessWidget {
  const LogoPuesto({super.key, this.tamano = 76});

  /// Diámetro del círculo verde. El ancho y alto totales se escalan a partir de él.
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final r = tamano / 2;
    // Ancho: [-1.00 R .. +1.90 R] = 2.90 R; Alto: [-1.42 R .. +1.42 R] = 2.84 R.
    return Semantics(
      label: 'Logotipo de PuestoUCO',
      child: SizedBox(
        width: r * 2.92,
        height: r * 2.86,
        child: CustomPaint(painter: _LogoPuestoPainter(r)),
      ),
    );
  }
}

class _LogoPuestoPainter extends CustomPainter {
  const _LogoPuestoPainter(this.r);

  final double r;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = r * 1.01;
    final cy = size.height / 2;

    // 1. Círculo Verde Campus (#1B7F5A)
    canvas.drawCircle(
      Offset(cx, cy),
      r,
      Paint()..color = AppColors.verdeCampus,
    );

    // 2. Silueta blanca de la silla
    final silla = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.115 * r
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final xBack = cx - 0.25 * r;
    final yTop = cy - 0.42 * r;
    final yBot = cy + 0.40 * r;
    final ySeat = cy + 0.09 * r;
    final xFront = cx + 0.20 * r;
    final xSeatTip = cx + 0.28 * r;

    canvas.drawLine(Offset(xBack, yTop), Offset(xBack, yBot), silla);
    canvas.drawLine(Offset(xBack, ySeat), Offset(xSeatTip, ySeat), silla);
    canvas.drawLine(Offset(xFront, ySeat), Offset(xFront, yBot), silla);

    // 3. Tres ondas NFC concéntricas en Azul Tinta (#1F3A5F) degradadas
    final ondas = <(double, double, double)>[
      (1.24 * r, 46 * math.pi / 180, 1.00),
      (1.54 * r, 47 * math.pi / 180, 0.70),
      (1.84 * r, 48 * math.pi / 180, 0.42),
    ];
    for (final (radio, angulo, opacidad) in ondas) {
      final p = Paint()
        ..color = AppColors.azulTinta.withAlpha((255 * opacidad).round())
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.11 * r
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: radio),
        -angulo,
        angulo * 2,
        false,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_LogoPuestoPainter old) => old.r != r;
}

// ---------------------------------------------------------------------------
// Acciones con feedback.
// ---------------------------------------------------------------------------

void mostrarMensaje(BuildContext context, String texto, {bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  m?.hideCurrentSnackBar();
  m?.showSnackBar(SnackBar(
    content: Text(texto),
    backgroundColor: error ? AppColors.rojoOcupado : AppColors.azulTinta,
  ));
}

/// Ejecuta una acción asíncrona, muestra el error si falla y el mensaje de
/// éxito si va bien. Devuelve true si terminó bien.
Future<bool> ejecutar(BuildContext context, Future<void> Function() accion, {String? exito}) async {
  try {
    await accion();
    if (exito != null && context.mounted) mostrarMensaje(context, exito);
    return true;
  } catch (e) {
    if (context.mounted) mostrarMensaje(context, mensajeDeError(e), error: true);
    return false;
  }
}

Future<bool> confirmar(BuildContext context,
    {required String titulo, required String texto, String si = 'Confirmar', bool peligroso = false}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: Text(texto),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')),
        FilledButton(
          style: peligroso ? FilledButton.styleFrom(backgroundColor: AppColors.rojoOcupado) : null,
          onPressed: () => Navigator.pop(c, true),
          child: Text(si),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Botón rojo con borde (Liberar puesto, Cancelar reserva).
class BotonPeligro extends StatelessWidget {
  const BotonPeligro({super.key, required this.texto, required this.onPressed, this.icono});

  final String texto;
  final VoidCallback? onPressed;
  final IconData? icono;

  @override
  Widget build(BuildContext context) {
    final estilo = OutlinedButton.styleFrom(
      foregroundColor: AppColors.rojoOcupado,
      side: const BorderSide(color: AppColors.rojoOcupado),
    );
    if (icono == null) return OutlinedButton(style: estilo, onPressed: onPressed, child: Text(texto));
    return OutlinedButton.icon(style: estilo, onPressed: onPressed, icon: Icon(icono), label: Text(texto));
  }
}
