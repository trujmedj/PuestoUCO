import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/ajustes.dart';
import '../../core/errores.dart';
import '../../core/formato.dart';
import '../../core/theme.dart';
import '../../domain/modelos.dart';
import '../../domain/textos.dart';
import '../../providers.dart';
import '../../ui/widgets/comunes.dart';

/// Hojas inferiores para elegir franja (CU-05 ReservarPuesto, CU-14 ReservarSalaGrupo).
Future<void> mostrarReservarPuesto(BuildContext context, Recurso puesto, {bool ahora = false}) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => SelectorFranja(recurso: puesto, soloAhora: ahora),
  );
}

/// Horas de inicio posibles dentro del horario de la biblioteca (sin filtrar
/// reservas de otras personas). `null` representa «Ahora mismo».
List<DateTime?> opcionesInicioHorario(DateTime ahora, Ajustes ajustes, {required bool manana}) {
  final dia = inicioDia(ahora).add(Duration(days: manana ? 1 : 0));
  final abre = ajustes.apertura(dia);
  final ultimo = ajustes.cierre(dia).subtract(const Duration(minutes: 15));
  final opciones = <DateTime?>[];
  if (!manana && !ahora.isBefore(abre) && !ahora.isAfter(ultimo)) opciones.add(null);
  var t = abre;
  if (!manana) {
    final m = ahora.minute < 30 ? 30 : 60;
    final siguiente = DateTime(ahora.year, ahora.month, ahora.day, ahora.hour).add(Duration(minutes: m));
    if (siguiente.isAfter(t)) t = siguiente;
  }
  while (!t.isAfter(ultimo)) {
    opciones.add(t);
    t = t.add(const Duration(minutes: 30));
  }
  return opciones;
}

/// Horas de inicio libres (excluye las que caen dentro de una reserva ajena o
/// dejan menos de 15 minutos antes de la siguiente reserva).
List<DateTime?> opcionesInicioDisponibles(
  DateTime ahora,
  Ajustes ajustes, {
  required bool manana,
  required List<Periodo> ocupados,
}) {
  bool libre(DateTime t) {
    final minimo = Periodo(t, t.add(const Duration(minutes: 15)));
    return !ocupados.any((p) => p.solapa(minimo));
  }

  final dia = inicioDia(ahora).add(Duration(days: manana ? 1 : 0));
  final abre = ajustes.apertura(dia);
  final ultimo = ajustes.cierre(dia).subtract(const Duration(minutes: 15));

  final base = opcionesInicioHorario(ahora, ajustes, manana: manana);
  final tieneAhora = base.contains(null) && libre(ahora);
  final horas = <DateTime>{
    for (final o in base)
      if (o != null && libre(o)) o,
  };
  // Tras cada reserva ajena se ofrece el primer cuarto de hora libre: si termina
  // a las 14:31 se puede empezar a las 14:45 en vez de esperar a las 15:00.
  for (final p in ocupados) {
    var f = DateTime(p.fin.year, p.fin.month, p.fin.day, p.fin.hour, p.fin.minute);
    if (f.isBefore(p.fin)) f = f.add(const Duration(minutes: 1));
    final resto = f.minute % 15;
    if (resto != 0) f = f.add(Duration(minutes: 15 - resto));
    if (mismoDia(f, dia) &&
        !f.isBefore(abre) &&
        !f.isAfter(ultimo) &&
        (manana || f.isAfter(ahora)) &&
        libre(f)) {
      horas.add(f);
    }
  }
  final ordenadas = horas.toList()..sort();
  return [if (tieneAhora) null, ...ordenadas];
}

/// Selector de día, hora de inicio y duración. Para salas añade invitados.
class SelectorFranja extends ConsumerStatefulWidget {
  const SelectorFranja({super.key, required this.recurso, this.soloAhora = false});

  final Recurso recurso;
  final bool soloAhora;

  @override
  ConsumerState<SelectorFranja> createState() => _SelectorFranjaState();
}

class _SelectorFranjaState extends ConsumerState<SelectorFranja> {
  bool _manana = false;
  DateTime? _inicio; // null = ahora
  Duration _duracion = const Duration(hours: 2);
  bool _enviando = false;
  String? _error;
  final _invitado = TextEditingController();
  final List<String> _invitados = [];
  late Future<List<Periodo>> _ocupados;
  List<Periodo> _ocupadosLista = const [];
  bool _cargandoOcupados = true;

  bool get _esSala => widget.recurso.tipo == TipoRecurso.sala;

  @override
  void initState() {
    super.initState();
    _ocupados = ref.read(puestosRepositoryProvider).periodosOcupados(widget.recurso.id, tipo: widget.recurso.tipo);
    _ocupados.then((l) {
      if (mounted) {
        setState(() {
          _ocupadosLista = l;
          _cargandoOcupados = false;
        });
      }
    }, onError: (_) {
      if (mounted) setState(() => _cargandoOcupados = false);
    });
  }

  /// Reserva in situ: quien acaba de escanear la etiqueta del puesto está
  /// sentado en él, así que se reserva desde ahora y se hace el check-in a la vez.
  bool get _insitu => widget.soloAhora && !_esSala;

  @override
  void dispose() {
    _invitado.dispose();
    super.dispose();
  }

  void _anadirInvitado() {
    final c = _invitado.text.trim().toLowerCase();
    if (c.isEmpty) return;
    if (_invitados.length + 2 > widget.recurso.capacidad) {
      mostrarMensaje(context, 'Se supera la capacidad de la sala (${widget.recurso.capacidad}).', error: true);
      return;
    }
    setState(() {
      if (!_invitados.contains(c)) _invitados.add(c);
      _invitado.clear();
    });
  }

  Future<void> _confirmar() async {
    final ahora = ref.read(relojProvider)();
    final esAhora = _inicio == null;
    final inicio = _inicio ?? ahora;
    setState(() {
      _enviando = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.maybeOf(context);
    final router = GoRouter.of(context);
    try {
      DateTime finReal = inicio.add(_duracion);
      if (_esSala) {
        await ref.read(salasRepositoryProvider).reservarSala(widget.recurso.id, inicio, _duracion, _invitados);
      } else {
        final puestos = ref.read(puestosRepositoryProvider);
        if (_insitu) {
          final reserva = await puestos.ocuparPuestoAhora(widget.recurso.id, _duracion);
          finReal = reserva.fin;
        } else {
          await puestos.reservarPuesto(widget.recurso.id, inicio, _duracion, ahora: esAhora);
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      if (!_esSala) router.go('/reservas');
      final mensaje = _esSala
          ? 'Sala reservada. Invitaciones enviadas.'
          : _insitu
              ? 'Puesto ocupado hasta las ${hhmm(finReal)}. ¡A estudiar!'
              : 'Puesto reservado. Toca su etiqueta para hacer check-in.';
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(mensaje), backgroundColor: AppColors.azulTinta));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _enviando = false;
        _error = mensajeDeError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ajustes = ref.watch(ajustesActualesProvider);
    final ahora = ref.watch(ticMinutoProvider).valueOrNull ?? DateTime.now();
    final opcionesHorario = opcionesInicioHorario(ahora, ajustes, manana: _manana);
    final opciones = opcionesInicioDisponibles(ahora, ajustes, manana: _manana, ocupados: _ocupadosLista);
    final cerradoPorHorario = opcionesHorario.isEmpty || (widget.soloAhora && !opcionesHorario.contains(null));
    final sinFranjasLibres = !cerradoPorHorario && (opciones.isEmpty || (widget.soloAhora && !opciones.contains(null)));
    if (!opciones.contains(_inicio)) _inicio = opciones.isEmpty ? null : opciones.first;
    // La reserva no puede pasar de la hora de cierre de la biblioteca.
    final inicio = _inicio ?? ahora;
    final cierre = ajustes.cierre(inicio);
    final hastaCierre = cierre.difference(inicio).inMinutes;
    var maxMin = ajustes.maxDuracionReserva.inMinutes;
    if (hastaCierre < maxMin) maxMin = (hastaCierre ~/ 15) * 15;
    // Tampoco puede pisar la siguiente reserva de otra persona.
    DateTime? siguienteReserva;
    for (final p in _ocupadosLista) {
      if (p.inicio.isAfter(inicio) && (siguienteReserva == null || p.inicio.isBefore(siguienteReserva))) {
        siguienteReserva = p.inicio;
      }
    }
    final hastaSiguiente = siguienteReserva?.difference(inicio).inMinutes;
    if (hastaSiguiente != null && hastaSiguiente < maxMin) maxMin = (hastaSiguiente ~/ 15) * 15;
    final sinHueco = _insitu && (sinFranjasLibres || (hastaSiguiente != null && hastaSiguiente < 15));
    final bloqueado = cerradoPorHorario || sinFranjasLibres || sinHueco;
    if (maxMin < 15) maxMin = 15;
    if (_duracion.inMinutes > maxMin) _duracion = Duration(minutes: maxMin);
    if (_duracion.inMinutes < 15) _duracion = const Duration(minutes: 15);
    final r = widget.recurso;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(context).viewInsets.bottom + 20),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_insitu ? 'Ocupar ${r.nombre}' : 'Reservar ${r.nombre}',
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              Text(
                _esSala
                    ? 'Capacidad ${r.capacidad} · quórum ${ajustes.quorumSala} en ${ajustes.ventanaQuorum.inMinutes} min'
                    : '${textoCaracteristicas(r.caracteristicas)}${r.caracteristicas.isEmpty ? '' : ' · '}${r.ubicacion}',
                style: const TextStyle(color: AppColors.grisPizarra),
              ),
              const SizedBox(height: 16),
              if (!widget.soloAhora) ...[
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Hoy')),
                    ButtonSegment(value: true, label: Text('Mañana')),
                  ],
                  selected: {_manana},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() {
                    _manana = s.first;
                    _inicio = null;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 12),
                InputDecorator(
                  decoration: const InputDecoration(labelText: 'Hora de inicio', prefixIcon: Icon(Icons.schedule)),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<DateTime?>(
                      value: opciones.contains(_inicio) ? _inicio : null,
                      hint: Text(_cargandoOcupados ? 'Comprobando disponibilidad…' : 'Sin horas disponibles'),
                      isExpanded: true,
                      isDense: true,
                      items: [
                        for (final o in opciones)
                          DropdownMenuItem<DateTime?>(value: o, child: Text(o == null ? 'Ahora mismo' : hhmm(o))),
                      ],
                      onChanged: opciones.isEmpty ? null : (v) => setState(() => _inicio = v),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (sinHueco)
                const CajaInfo(
                  texto: 'Este puesto tiene otra reserva activa o a punto de empezar. Busca otro libre en el mapa.',
                  icono: Icons.event_busy,
                  color: AppColors.ambarAviso,
                )
              else if (cerradoPorHorario)
                CajaInfo(
                  texto: _manana
                      ? 'La biblioteca no tiene horario disponible mañana.'
                      : 'La biblioteca está cerrada ahora (horario ${hhmmDeMinutos(ajustes.aperturaMin)}–'
                          '${hhmmDeMinutos(ajustes.cierreMin)}). Puedes reservar para mañana.',
                  icono: Icons.lock_clock,
                  color: AppColors.ambarAviso,
                )
              else if (sinFranjasLibres)
                CajaInfo(
                  texto: _manana
                      ? 'No quedan franjas libres mañana para este recurso.'
                      : 'Todas las horas restantes de hoy están reservadas. Puedes probar mañana o elegir otro.',
                  icono: Icons.event_busy,
                  color: AppColors.ambarAviso,
                )
              else ...[
              Text('Duración: ${duracionTexto(_duracion)}', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (maxMin > 15)
                Slider(
                  value: _duracion.inMinutes.toDouble().clamp(15.0, maxMin.toDouble()),
                  min: 15,
                  max: maxMin.toDouble(),
                  divisions: (maxMin - 15) ~/ 15,
                  label: duracionTexto(_duracion),
                  onChanged: (v) => setState(() => _duracion = Duration(minutes: (v / 15).round() * 15)),
                ),
              Text(
                siguienteReserva != null && siguienteReserva.difference(inicio).inMinutes <= maxMin + 15
                    ? 'Hasta las ${hhmm(inicio.add(_duracion))} · el puesto está reservado a las ${hhmm(siguienteReserva)}'
                    : 'Hasta las ${hhmm(inicio.add(_duracion))} · la biblioteca cierra a las ${hhmm(cierre)}',
                style: const TextStyle(fontSize: 12.5, color: AppColors.grisPizarra),
              ),
              const SizedBox(height: 8),
            ],
            FutureBuilder<List<Periodo>>(
              future: _ocupados,
              builder: (context, snap) {
                final lista = snap.data ?? const <Periodo>[];
                if (lista.isEmpty) {
                  return const CajaInfo(
                      texto: 'No hay reservas en las próximas 48 h.', icono: Icons.event_available, color: AppColors.verdeCampus);
                }
                return CajaInfo(
                  icono: Icons.event_busy,
                  color: AppColors.ambarAviso,
                  texto: 'Ya reservado: ${lista.map((p) => '${mismoDia(p.inicio, ahora) ? 'hoy' : 'mañana'} ${hhmm(p.inicio)}–${hhmm(p.fin)}').join(', ')}',
                );
              },
            ),
            if (_esSala) ...[
              const SizedBox(height: 16),
              const Text('Invitar miembros', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _invitado,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(hintText: 'correo@uco.es', isDense: true),
                      onSubmitted: (_) => _anadirInvitado(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(onPressed: _anadirInvitado, icon: const Icon(Icons.person_add_alt)),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                children: [
                  for (final c in _invitados)
                    InputChip(label: Text(c), onDeleted: () => setState(() => _invitados.remove(c))),
                ],
              ),
              const Text('Prueba con i22sagus@uco.es, i22trmej@uco.es, i22mamua@uco.es o i82govij@uco.es',
                  style: TextStyle(fontSize: 11.5, color: AppColors.grisPizarra)),
            ],
            const SizedBox(height: 16),
            if (_insitu)
              const CajaInfo(
                texto: 'Estás en el puesto: se reserva desde ahora y se hace el check-in a la vez.',
                icono: Icons.nfc,
                color: AppColors.verdeCampus,
              )
            else if (!_esSala)
              CajaInfo(
                texto: 'Tendrás ${ajustes.ventanaCheckIn.inMinutes} min desde el inicio para tocar la etiqueta del puesto. '
                    'Si no, se libera y suma un strike.',
              ),
            const SizedBox(height: 16),
            if (_error != null) ...[
              CajaInfo(texto: _error!, icono: Icons.error_outline, color: AppColors.rojoOcupado),
              const SizedBox(height: 12),
            ],
            FilledButton(
              onPressed: _enviando || _cargandoOcupados || bloqueado ? null : _confirmar,
              child: Text(_enviando
                  ? 'Reservando…'
                  : _insitu
                      ? 'Sentarme aquí'
                      : 'Confirmar reserva'),
            ),
          ],
        ),
      ),
      ),
    );
  }
}
