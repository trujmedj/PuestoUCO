import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/ajustes.dart';
import '../../core/config.dart';
import '../../core/errores.dart';
import '../../domain/estadisticas.dart';
import '../../domain/modelos.dart';
import '../../domain/toque_inteligente.dart';
import '../repositorios.dart';
import 'mapeo.dart';

/// Backend real sobre Supabase (apartado 1.4):
///  - las lecturas son consultas a tablas protegidas por RLS;
///  - cada cambio de estado es una función RPC de PostgreSQL;
///  - los Stream se refrescan con Supabase Realtime (y cada 30 s, para los
///    estados que cambian con la hora).
class SupabaseBackend implements Backend {
  SupabaseBackend(this.db);

  final SupabaseClient db;

  @override
  DateTime Function() get reloj => DateTime.now;

  Perfil? _perfil;
  Ajustes _ajustes = Ajustes.normales();
  bool _recuperacionPendiente = false;
  bool _enPrimerPlano = true;
  bool _resumenRpcDisponible = true;
  final _sesion = StreamController<Perfil?>.broadcast();
  final _recuperacion = StreamController<bool>.broadcast();
  final _cambios = StreamController<String>.broadcast();
  RealtimeChannel? _canal;
  StreamSubscription<AuthState>? _subAuth;

  static const _tablasRealtime = [
    'ajustes', 'perfiles', 'recursos', 'reservas', 'miembros_grupo', 'prestamos', 'incidencias',
    'strikes', 'sesiones_estudio', 'alertas', 'avisos', 'objetos', 'encontrados',
  ];
  static const _activas = ['reservado', 'ocupado', 'pausado'];

  String? get _uid => db.auth.currentUser?.id;

  String _uidOError() {
    final u = _uid;
    if (u == null) throw AppException.sinSesion;
    return u;
  }

  /// Carga la sesión guardada, los ajustes y se suscribe a los cambios.
  Future<void> iniciar() async {
    _subAuth = db.auth.onAuthStateChange.listen((estado) async {
      if (estado.event == AuthChangeEvent.tokenRefreshed) return;
      if (estado.event == AuthChangeEvent.passwordRecovery) {
        _recuperacionPendiente = true;
        _recuperacion.add(true);
      }
      await _cargarPerfil();
      await _cargarAjustes();
      _suscribirRealtime();
      _cambios.add('*');
    });
    await _cargarPerfil();
    await _cargarAjustes();
    _suscribirRealtime();
  }

  Future<void> _cargarPerfil() async {
    final uid = _uid;
    if (uid == null) {
      _perfil = null;
    } else {
      try {
        final fila = await db.from('perfiles').select().eq('id', uid).maybeSingle();
        _perfil = fila == null ? null : perfilDe(fila);
      } catch (_) {
        _perfil = null;
      }
    }
    _sesion.add(_perfil);
  }

  Future<Ajustes> _cargarAjustes() async {
    if (_uid == null) return _ajustes;
    try {
      final fila = await db.from('ajustes').select().maybeSingle();
      if (fila != null) _ajustes = ajustesDe(fila);
    } catch (_) {}
    return _ajustes;
  }

  void _suscribirRealtime() {
    final anterior = _canal;
    if (anterior != null) db.removeChannel(anterior);
    var canal = db.channel('puestouco-${DateTime.now().millisecondsSinceEpoch}');
    for (final t in _tablasRealtime) {
      canal = canal.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: t,
        callback: (_) {
          if (_enPrimerPlano && !_cambios.isClosed) _cambios.add(t);
        },
      );
    }
    _canal = canal..subscribe();
  }

  @override
  void setEnPrimerPlano(bool activo) {
    if (_enPrimerPlano == activo) return;
    _enPrimerPlano = activo;
    if (activo && !_cambios.isClosed) _cambios.add('*');
  }

  @override
  void dispose() {
    _subAuth?.cancel();
    final c = _canal;
    if (c != null) db.removeChannel(c);
    _sesion.close();
    _recuperacion.close();
    _cambios.close();
  }

  /// Stream que se recarga al conectarse, cuando cambia alguna de [tablas]
  /// (Realtime) y cada 30 segundos.
  Stream<T> _vigilar<T>(
    Set<String> tablas,
    Future<T> Function() cargar, {
    Duration debounce = const Duration(milliseconds: 250),
  }) {
    late final StreamController<T> c;
    StreamSubscription<String>? sub;
    Timer? periodico;
    Timer? espera;
    var cargando = false;
    var pendiente = false;

    Future<void> recargar() async {
      if (cargando) {
        pendiente = true;
        return;
      }
      cargando = true;
      try {
        final v = await cargar();
        if (!c.isClosed) c.add(v);
      } catch (e, st) {
        if (!c.isClosed) c.addError(_traducir(e), st);
      } finally {
        cargando = false;
        if (pendiente && !c.isClosed) {
          pendiente = false;
          recargar();
        }
      }
    }

    c = StreamController<T>(
      onListen: () {
        recargar();
        sub = _cambios.stream.where((t) => t == '*' || tablas.contains(t)).listen((_) {
          espera?.cancel();
          espera = Timer(debounce, recargar);
        });
        periodico = Timer.periodic(const Duration(seconds: 30), (_) {
          if (_enPrimerPlano) recargar();
        });
      },
      onCancel: () async {
        espera?.cancel();
        periodico?.cancel();
        await sub?.cancel();
      },
    );
    return c.stream;
  }

  /// Llama a una función RPC y traduce sus errores.
  /// Solo las RPC que modifican datos notifican a los streams ([notificar]).
  Future<dynamic> _rpc(String funcion, [Map<String, dynamic>? params, bool notificar = true]) async {
    try {
      final r = await db.rpc(funcion, params: params);
      if (notificar) _cambios.add('*'); // refresco inmediato, sin esperar a Realtime
      return r;
    } catch (e) {
      throw _traducir(e);
    }
  }

  Object _traducir(Object e) {
    if (e is AppException) return e;
    if (e is PostgrestException) {
      return AppException.desdePostgrest(codigo: e.code, mensaje: e.message, detalle: e.details?.toString());
    }
    if (e is AuthException) {
      final m = e.message.toLowerCase();
      final codigo = e.code ?? '';
      if (codigo == 'invalid_credentials' || m.contains('invalid login')) return AppException.credenciales;
      if (codigo == 'email_not_confirmed' || m.contains('not confirmed')) return AppException.noVerificada;
      if (codigo == 'user_already_exists' || codigo == 'email_exists' || m.contains('already registered')) {
        return AppException.correoEnUso;
      }
      if (codigo == 'over_email_send_rate_limit' || codigo == 'over_request_rate_limit' || m.contains('rate limit')) {
        return const AppException(
          'LIMITE_CORREOS',
          'Se ha superado el límite de envío de correos. Espera unos minutos e inténtalo de nuevo.',
        );
      }
      if (m.contains('database error')) return AppException.correoNoInstitucional;
      if (codigo == 'weak_password' || m.contains('password')) {
        return const AppException('CONTRASENA', 'La contraseña es demasiado débil (mínimo 8 caracteres).');
      }
      return AppException('AUTH', e.message);
    }
    if (e is SocketException || e is TimeoutException) {
      return const AppException('SIN_RED', 'Sin conexión: no se ha podido completar la acción.');
    }
    return e;
  }

  static String _iso(DateTime d) => d.toUtc().toIso8601String();

  String _token(String prefijo) {
    const c = 'abcdefghijkmnpqrstuvwxyz23456789';
    final r = Random.secure();
    return prefijo + List.generate(12, (_) => c[r.nextInt(c.length)]).join();
  }

  // ===========================================================================
  // Auth
  // ===========================================================================
  @override
  Perfil? get usuarioActual => _uid == null ? null : _perfil;

  @override
  Stream<Perfil?> watchSesion() async* {
    yield usuarioActual;
    yield* _sesion.stream;
  }

  @override
  Future<void> iniciarSesion(String email, String contrasena) async {
    try {
      await db.auth.signInWithPassword(email: email.trim().toLowerCase(), password: contrasena);
    } catch (e) {
      throw _traducir(e);
    }
    // RF-02: una única sesión activa por usuario.
    try {
      await db.auth.signOut(scope: SignOutScope.others);
    } catch (_) {}
    await _cargarPerfil();
    await _cargarAjustes();
  }

  @override
  Future<void> registrar(String nombre, String email, String contrasena) async {
    final correo = email.trim().toLowerCase();
    if (!AppConfig.esCorreoInstitucional(correo)) throw AppException.correoNoInstitucional;
    // Comprobación previa en BD (rechaza tanto cuentas confirmadas como sin confirmar).
    try {
      final existe = await db.rpc('correo_registrado', params: {'p_email': correo});
      if (existe == true) throw AppException.correoEnUso;
    } on AppException {
      rethrow;
    } catch (_) {
      // Si la migración aún no se ha aplicado, seguimos con la comprobación de signUp.
    }
    try {
      final res = await db.auth.signUp(
        email: correo,
        password: contrasena,
        data: {'nombre': nombre.trim()},
        emailRedirectTo: AppConfig.urlAuth,
      );
      // Con confirmación activada, Supabase Auth devuelve 200 OK y identities vacía
      // si el correo ya estaba registrado (anti-enumeración).
      if (res.user != null && (res.user!.identities == null || res.user!.identities!.isEmpty)) {
        throw AppException.correoEnUso;
      }
      if (res.session != null) {
        await _cargarPerfil();
        await _cargarAjustes();
      }
    } catch (e) {
      throw _traducir(e);
    }
  }

  @override
  Future<void> reenviarVerificacion(String email) async {
    try {
      await db.auth.resend(
        type: OtpType.signup,
        email: email.trim().toLowerCase(),
        emailRedirectTo: AppConfig.urlAuth,
      );
    } catch (e) {
      throw _traducir(e);
    }
  }

  @override
  Future<void> recuperarContrasena(String email) async {
    final correo = email.trim().toLowerCase();
    if (!AppConfig.esCorreoInstitucional(correo)) throw AppException.correoNoInstitucional;
    try {
      await db.auth.resetPasswordForEmail(correo, redirectTo: AppConfig.urlAuth);
    } catch (e) {
      throw _traducir(e);
    }
  }

  @override
  Future<void> actualizarContrasena(String nuevaContrasena) async {
    if (nuevaContrasena.length < 8) {
      throw const AppException('CONTRASENA', 'La contraseña debe tener al menos 8 caracteres.');
    }
    try {
      await db.auth.updateUser(UserAttributes(password: nuevaContrasena));
      _recuperacionPendiente = false;
      _recuperacion.add(false);
    } catch (e) {
      throw _traducir(e);
    }
  }

  @override
  bool get recuperacionPendiente => _recuperacionPendiente;

  @override
  Stream<bool> watchRecuperacionPendiente() async* {
    yield _recuperacionPendiente;
    yield* _recuperacion.stream;
  }

  @override
  void limpiarRecuperacionPendiente() {
    _recuperacionPendiente = false;
    _recuperacion.add(false);
  }

  @override
  Future<List<UsuarioDemo>> usuariosDemo() async {
    try {
      final filas = await _rpc('usuarios_demo', null, false) as List;
      return filas.map((f) {
        final m = Map<String, dynamic>.from(f as Map);
        return UsuarioDemo(
          nombre: texto(m['nombre']),
          email: texto(m['email']),
          rol: Rol.values.byName(texto(m['rol']).isEmpty ? 'estudiante' : m['rol'] as String),
        );
      }).toList();
    } catch (_) {
      // Respaldo con las cuentas iniciales si todavía no se ha aplicado la migración.
      return const [
        UsuarioDemo(nombre: 'Personal de Biblioteca', email: 'biblioteca@uco.es', rol: Rol.personal),
        UsuarioDemo(nombre: 'Antonio Matas Muñoz', email: 'i22mamua@uco.es', rol: Rol.estudiante),
        UsuarioDemo(nombre: 'Carlos Montero Hidalgo', email: 'i22mohic@uco.es', rol: Rol.estudiante),
        UsuarioDemo(nombre: 'Jorge González Vidal', email: 'i82govij@uco.es', rol: Rol.estudiante),
        UsuarioDemo(nombre: 'José Trujillo Medina', email: 'i22trmej@uco.es', rol: Rol.estudiante),
        UsuarioDemo(nombre: 'Sergio Sampedro Guerrero', email: 'i22sagus@uco.es', rol: Rol.estudiante),
      ];
    }
  }

  @override
  Future<void> cerrarSesion() async {
    await db.auth.signOut();
    _perfil = null;
    _sesion.add(null);
  }

  @override
  Future<void> setRankingVisible(bool visible) async {
    await _rpc('set_ranking_visible', {'p_visible': visible});
    await _cargarPerfil();
  }

  @override
  Future<void> eliminarCuenta() async {
    await _rpc('eliminar_cuenta');
    try {
      await db.auth.signOut(scope: SignOutScope.local);
    } catch (_) {}
    _perfil = null;
    _sesion.add(null);
  }

  // ===========================================================================
  // Ajustes y avisos
  // ===========================================================================
  @override
  Ajustes get ajustesActuales => _ajustes;

  @override
  Stream<Ajustes> watchAjustes() => _vigilar({'ajustes'}, _cargarAjustes);

  @override
  Future<void> setModoDemo(bool demo) => _rpc('set_modo_demo', {'p_demo': demo});

  @override
  Future<void> setEnRedUniversidad(bool enRed) => _rpc('set_simular_fuera_red', {'p_fuera': !enRed});

  @override
  Stream<List<Aviso>> watchAvisos() => _vigilar({'avisos'}, () async {
        final uid = _uid;
        if (uid == null) return <Aviso>[];
        final filas =
            await db.from('avisos').select().eq('usuario_id', uid).order('fecha', ascending: false).limit(60);
        return filas.map(avisoDe).toList();
      });

  @override
  Future<void> marcarLeidos() => _rpc('marcar_avisos_leidos');

  // ===========================================================================
  // Inicio
  // ===========================================================================
  @override
  Stream<ResumenInicio> watchResumenInicio() => _vigilar(
        {'recursos', 'objetos', 'sesiones_estudio', 'avisos', 'incidencias'},
        () async {
          final uid = _uid;
          if (uid == null) {
            return const ResumenInicio(
              puestosLibres: 0,
              salasLibres: 0,
              materialDisponible: 0,
              misObjetos: 0,
              objetosPerdidos: 0,
              rachaDias: 0,
              minutosSemana: 0,
              avisosNoLeidos: 0,
              incidenciasAbiertas: 0,
            );
          }
          if (_resumenRpcDisponible) {
            try {
              final j = Map<String, dynamic>.from(await _rpc('resumen_inicio', null, false) as Map);
              final sesiones = ((j['sesiones'] as List?) ?? const [])
                  .map((s) => sesionDe(Map<String, dynamic>.from(s as Map)))
                  .toList();
              final stats = calcularEstadisticas(sesiones, DateTime.now());
              return ResumenInicio(
                puestosLibres: entero(j['puestos_libres']),
                salasLibres: entero(j['salas_libres']),
                materialDisponible: entero(j['material_disponible']),
                misObjetos: entero(j['mis_objetos']),
                objetosPerdidos: entero(j['objetos_perdidos']),
                rachaDias: stats.rachaDias,
                minutosSemana: stats.minutosSemana,
                avisosNoLeidos: entero(j['avisos_no_leidos']),
                incidenciasAbiertas: entero(j['incidencias_abiertas']),
              );
            } on AppException catch (e) {
              // Si la RPC aún no existe en la base de datos se usa el cálculo en cliente.
              if (e.codigo != AppException.funcionNoDisponible.codigo) rethrow;
              _resumenRpcDisponible = false;
            }
          }
          final esPersonal = _perfil?.esPersonal ?? false;
          final resultados = await Future.wait<dynamic>([
            db.from('recursos').select('tipo, estado, estado_material').eq('activo', true),
            db.from('objetos').select('perdido').eq('dueno_id', uid),
            _misSesiones(uid),
            db.from('avisos').select('id').eq('usuario_id', uid).eq('leido', false),
            if (esPersonal) db.from('incidencias').select('id').eq('estado', 'abierta'),
          ]);
          final recursos = resultados[0] as List<dynamic>;
          final objetos = resultados[1] as List<dynamic>;
          final sesiones = resultados[2] as List<SesionEstudio>;
          final avisos = resultados[3] as List<dynamic>;
          final incidencias = esPersonal ? resultados[4] as List<dynamic> : const <dynamic>[];
          var puestos = 0, salas = 0, material = 0;
          for (final r in recursos) {
            switch (r['tipo']) {
              case 'puesto':
                if (r['estado'] == 'libre') puestos++;
              case 'sala':
                if (r['estado'] == 'libre') salas++;
              case 'material':
                if (r['estado_material'] == 'disponible') material++;
            }
          }
          final stats = calcularEstadisticas(sesiones, DateTime.now());
          return ResumenInicio(
            puestosLibres: puestos,
            salasLibres: salas,
            materialDisponible: material,
            misObjetos: objetos.length,
            objetosPerdidos: objetos.where((o) => o['perdido'] == true).length,
            rachaDias: stats.rachaDias,
            minutosSemana: stats.minutosSemana,
            avisosNoLeidos: avisos.length,
            incidenciasAbiertas: incidencias.length,
          );
        },
        debounce: const Duration(milliseconds: 500),
      );

  // ===========================================================================
  // Etiquetas (toque inteligente)
  // ===========================================================================
  @override
  Future<ContextoEtiqueta> contextoEtiqueta(String token) async {
    final j = Map<String, dynamic>.from(await _rpc('contexto_etiqueta', {'p_token': token}, false) as Map);
    if (j['tipo'] == 'objeto') {
      return ContextoObjeto(
        token: token,
        ficha: fichaDe(Map<String, dynamic>.from(j['ficha'] as Map)),
        esMio: j['es_mio'] == true,
        rol: j['rol'] == null ? null : Rol.values.byName(j['rol'] as String),
      );
    }
    final recurso = recursoDe(Map<String, dynamic>.from(j['recurso'] as Map));
    final estadoTexto = (j['recurso'] as Map)['estado'] as String? ?? 'libre';
    final estadoMat = (j['recurso'] as Map)['estado_material'] as String? ?? 'disponible';
    ReservaSalaVista? sala;
    if (j['mi_sala_aqui'] != null) {
      final s = Map<String, dynamic>.from(j['mi_sala_aqui'] as Map);
      final reserva = reservaDe(Map<String, dynamic>.from(s['reserva'] as Map));
      final miembros = ((s['miembros'] as List?) ?? const [])
          .map((m) => miembroDe(Map<String, dynamic>.from(m as Map)))
          .toList();
      final uid = _uidOError();
      final yo = miembros.firstWhere((m) => m.usuarioId == uid, orElse: () => miembros.first);
      sala = ReservaSalaVista(reserva: reserva, sala: recurso, miembros: miembros, yo: yo);
    }
    return ContextoRecurso(
      token: token,
      recurso: recurso,
      estado: EstadoRecurso.values.byName(estadoTexto),
      rol: Rol.values.byName(j['rol'] as String? ?? 'estudiante'),
      penalizado: j['penalizado'] == true,
      pausasHoy: (j['pausas_hoy'] as num?)?.toInt() ?? 0,
      miReservaAqui:
          j['mi_reserva_aqui'] == null ? null : reservaDe(Map<String, dynamic>.from(j['mi_reserva_aqui'] as Map)),
      tengoOtraReservaPuesto: j['tengo_otra_reserva_puesto'] == true,
      miSalaAqui: sala,
      estadoMaterial: recurso.tipo == TipoRecurso.material ? EstadoMaterial.values.byName(estadoMat) : null,
      miPrestamo: j['mi_prestamo'] == null ? null : prestamoDe(Map<String, dynamic>.from(j['mi_prestamo'] as Map)),
      incidenciasAbiertas: ((j['recurso'] as Map)['incidencias_abiertas'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  List<EtiquetaDemo> etiquetasDemo() {
    String url(String token) => AppConfig.urlEtiqueta(token);
    return [
      EtiquetaDemo('Puesto B-14', 'Puesto · Zona B', url('tokb14')),
      EtiquetaDemo('Puesto A-07', 'Puesto con incidencia abierta', url('toka07')),
      EtiquetaDemo('Puesto B-02', 'Puesto (puede estar ocupado)', url('tokb02')),
      EtiquetaDemo('Sala de grupo 1', 'Sala · Planta 1', url('toksala1')),
      EtiquetaDemo('Portátil Dell 14"', 'Material de préstamo', url('tokmat021')),
      EtiquetaDemo('Calculadora Casio', 'Material de préstamo', url('tokmat008')),
      EtiquetaDemo('Mochila azul', 'Objeto personal de Carlos', url('tokomochila')),
      EtiquetaDemo('Estuche negro', 'Objeto perdido de José', url('tokoestuche')),
      const EtiquetaDemo('Etiqueta de otro sistema', 'URL ajena: debe rechazarse', 'https://ejemplo.com/tag/123'),
    ];
  }

  // ===========================================================================
  // Puestos
  // ===========================================================================
  @override
  Future<List<String>> zonas() async {
    final filas = await db.from('recursos').select('zona').eq('tipo', 'puesto').eq('activo', true);
    final z = filas.map((f) => f['zona'] as String).toSet().toList()..sort();
    return z;
  }

  Future<Reserva?> _miReservaPuesto() async {
    final uid = _uid;
    if (uid == null) return null;
    final fila = await db
        .from('reservas')
        .select()
        .eq('usuario_id', uid)
        .eq('tipo', 'puesto')
        .inFilter('estado', _activas)
        .order('inicio')
        .limit(1)
        .maybeSingle();
    return fila == null ? null : reservaDe(fila);
  }

  @override
  Stream<List<PuestoVista>> watchPuestos(String zona) => _vigilar({'recursos', 'reservas'}, () async {
        if (_uid == null) return <PuestoVista>[];
        final resultados = await Future.wait<dynamic>([
          db.from('recursos').select().eq('tipo', 'puesto').eq('zona', zona).eq('activo', true).order('codigo'),
          _miReservaPuesto(),
        ]);
        final filas = resultados[0] as List<Map<String, dynamic>>;
        final mia = resultados[1] as Reserva?;
        final ahora = DateTime.now();
        return filas.map((f) {
          final r = recursoDe(f);
          return PuestoVista(
            recurso: r,
            estado: EstadoRecurso.values.byName(f['estado'] as String),
            incidenciasAbiertas: (f['incidencias_abiertas'] as num?)?.toInt() ?? 0,
            esMio: mia != null && mia.recursoId == r.id && mia.periodo.contiene(ahora),
          );
        }).toList();
      });

  @override
  Stream<Reserva?> watchMiReservaPuesto() => _vigilar({'reservas'}, _miReservaPuesto);

  @override
  Future<Recurso> recurso(String recursoId) async {
    final fila = await db.from('recursos').select().eq('id', recursoId).maybeSingle();
    if (fila == null) throw AppException.etiquetaDesconocida;
    return recursoDe(fila);
  }

  @override
  Future<List<Periodo>> periodosOcupados(String recursoId, {TipoRecurso? tipo}) async {
    final t = tipo ?? (await recurso(recursoId)).tipo;
    final filas = await _rpc('periodos_ocupados', {'p_tipo': t.name, 'p_recurso': recursoId}, false) as List;
    return filas.map((f) => periodoDe(Map<String, dynamic>.from(f as Map))).toList();
  }

  @override
  Future<Reserva> reservarPuesto(String recursoId, DateTime inicio, Duration duracion, {bool ahora = false}) async {
    final r = await _rpc('reservar_puesto', {
      'p_recurso': recursoId,
      'p_inicio': ahora ? null : _iso(inicio),
      'p_minutos': duracion.inMinutes,
    });
    return reservaDe(Map<String, dynamic>.from(r as Map));
  }

  @override
  Future<Reserva> ocuparPuestoAhora(String recursoId, Duration duracion) async {
    try {
      final r = await _rpc('ocupar_puesto', {
        'p_recurso': recursoId,
        'p_minutos': duracion.inMinutes,
      });
      return reservaDe(Map<String, dynamic>.from(r as Map));
    } on AppException catch (e) {
      // Respaldo si aún no se ha aplicado la migración con ocupar_puesto:
      // se usa p_inicio = null (reloj del servidor) para evitar desfases con el móvil.
      if (e.codigo != AppException.funcionNoDisponible.codigo) rethrow;
      final r = await reservarPuesto(recursoId, DateTime.now(), duracion, ahora: true);
      try {
        await hacerCheckIn(r.id);
        return r.copyWith(estado: EstadoReserva.ocupado, checkIn: r.inicio);
      } catch (_) {
        try {
          await liberar(r.id);
        } catch (_) {}
        rethrow;
      }
    }
  }

  @override
  Future<void> hacerCheckIn(String reservaId) => _rpc('hacer_check_in', {'p_reserva': reservaId});

  @override
  Future<void> pausar(String reservaId) => _rpc('pausar', {'p_reserva': reservaId});

  @override
  Future<void> reanudar(String reservaId) => _rpc('reanudar', {'p_reserva': reservaId});

  @override
  Future<void> liberar(String reservaId) => _rpc('liberar', {'p_reserva': reservaId});

  @override
  Future<void> ampliarReserva(String reservaId, Duration extra) =>
      _rpc('ampliar_reserva', {'p_reserva': reservaId, 'p_minutos': extra.inMinutes});

  @override
  Future<int> pausasHoy() async => ((await _rpc('pausas_hoy', null, false)) as num?)?.toInt() ?? 0;

  @override
  Stream<List<Reserva>> watchHistorial() => _vigilar({'reservas'}, () async {
        final uid = _uid;
        if (uid == null) return <Reserva>[];
        final filas = await db
            .from('reservas')
            .select('*, recurso:recursos(nombre)')
            .eq('usuario_id', uid)
            .order('inicio', ascending: false)
            .limit(80);
        return filas.map(reservaDe).where((r) => !r.estado.activa).take(50).toList();
      });

  @override
  Stream<List<Strike>> watchStrikes() => _vigilar({'strikes'}, () async {
        final uid = _uid;
        if (uid == null) return <Strike>[];
        final desde = DateTime.now().subtract(_ajustes.ventanaNoShows);
        final filas = await db
            .from('strikes')
            .select()
            .eq('usuario_id', uid)
            .gt('fecha', _iso(desde))
            .order('fecha', ascending: false);
        return filas.map(strikeDe).toList();
      });

  // ===========================================================================
  // Incidencias
  // ===========================================================================
  Future<String?> _subirFoto(String? ruta) async {
    if (ruta == null) return null;
    final uid = _uidOError();
    final destino = '$uid/${DateTime.now().millisecondsSinceEpoch}.jpg';
    try {
      await db.storage.from('fotos').upload(destino, File(ruta));
      return destino;
    } catch (_) {
      return null; // la foto es opcional: si falla, se envía sin ella
    }
  }

  @override
  Future<ResultadoIncidencia> reportarIncidencia({
    required String recursoId,
    required TipoIncidencia tipo,
    required bool utilizable,
    String descripcion = '',
    String? fotoPath,
  }) async {
    final foto = await _subirFoto(fotoPath);
    final r = Map<String, dynamic>.from(await _rpc('reportar_incidencia', {
      'p_recurso': recursoId,
      'p_tipo': tipo.name,
      'p_utilizable': utilizable,
      'p_descripcion': descripcion,
      'p_foto': foto,
    }) as Map);
    return ResultadoIncidencia(nueva: r['nueva'] == true, confirmaciones: (r['confirmaciones'] as num).toInt());
  }

  @override
  Future<List<Incidencia>> incidenciasAbiertas(String recursoId) async {
    final filas = await db.from('incidencias').select().eq('recurso_id', recursoId).eq('estado', 'abierta');
    return filas.map(incidenciaDe).toList();
  }

  @override
  Stream<List<IncidenciaVista>> watchIncidenciasAbiertas() => _vigilar({'incidencias', 'recursos'}, () async {
        if (_uid == null) return <IncidenciaVista>[];
        final filas = await db
            .from('incidencias')
            .select('*, recurso:recursos(*)')
            .eq('estado', 'abierta')
            .order('apertura', ascending: false);
        return filas
            .where((f) => f['recurso'] != null)
            .map((f) => IncidenciaVista(
                  incidencia: incidenciaDe(f),
                  recurso: recursoDe(Map<String, dynamic>.from(f['recurso'] as Map)),
                ))
            .toList();
      });

  @override
  Future<void> resolverIncidencia(String incidenciaId) => _rpc('resolver_incidencia', {'p_incidencia': incidenciaId});

  @override
  Future<String?> urlFoto(String fotoPath) async {
    try {
      return await db.storage.from('fotos').createSignedUrl(fotoPath, 3600);
    } catch (_) {
      return null;
    }
  }

  // ===========================================================================
  // Salas
  // ===========================================================================
  @override
  Stream<List<SalaVista>> watchSalas() => _vigilar({'recursos', 'reservas'}, () async {
        if (_uid == null) return <SalaVista>[];
        final resultados = await Future.wait<dynamic>([
          db.from('recursos').select().eq('tipo', 'sala').eq('activo', true).order('codigo'),
          _rpc('periodos_ocupados', {'p_tipo': 'sala'}, false),
        ]);
        final filas = resultados[0] as List<Map<String, dynamic>>;
        final periodos = resultados[1] as List;
        final porSala = <String, List<Periodo>>{};
        for (final p in periodos) {
          final m = Map<String, dynamic>.from(p as Map);
          final id = m['recurso_id'] as String?;
          if (id != null) (porSala[id] ??= []).add(periodoDe(m));
        }
        return filas.map((f) {
          final r = recursoDe(f);
          return SalaVista(
            sala: r,
            estado: EstadoRecurso.values.byName(f['estado'] as String),
            ocupados: porSala[r.id] ?? const [],
          );
        }).toList();
      });

  @override
  Stream<List<ReservaSalaVista>> watchMisReservasSala() => _vigilar({'reservas', 'miembros_grupo'}, () async {
        final uid = _uid;
        if (uid == null) return <ReservaSalaVista>[];
        final filas = await db
            .from('reservas')
            .select('*, recurso:recursos(*), miembros:miembros_grupo(*)')
            .eq('tipo', 'sala')
            .inFilter('estado', _activas)
            .order('inicio');
        final lista = <ReservaSalaVista>[];
        for (final f in filas) {
          final miembros = ((f['miembros'] as List?) ?? const [])
              .map((m) => miembroDe(Map<String, dynamic>.from(m as Map)))
              .toList()
            ..sort((a, b) {
              if (a.organizador != b.organizador) return a.organizador ? -1 : 1;
              return a.nombre.compareTo(b.nombre);
            });
          final yo = miembros.where((m) => m.usuarioId == uid);
          if (yo.isEmpty || f['recurso'] == null) continue;
          lista.add(ReservaSalaVista(
            reserva: reservaDe(f),
            sala: recursoDe(Map<String, dynamic>.from(f['recurso'] as Map)),
            miembros: miembros,
            yo: yo.first,
          ));
        }
        return lista;
      });

  @override
  Future<Reserva> reservarSala(String salaId, DateTime inicio, Duration duracion, List<String> invitados) async {
    final r = await _rpc('reservar_sala', {
      'p_sala': salaId,
      'p_inicio': _iso(inicio),
      'p_minutos': duracion.inMinutes,
      'p_invitados': invitados,
    });
    return reservaDe(Map<String, dynamic>.from(r as Map));
  }

  @override
  Future<void> invitar(String reservaId, List<String> emails) =>
      _rpc('invitar', {'p_reserva': reservaId, 'p_emails': emails});

  @override
  Future<void> responderInvitacion(String reservaId, bool aceptar) =>
      _rpc('responder_invitacion', {'p_reserva': reservaId, 'p_aceptar': aceptar});

  @override
  Future<void> confirmarLlegada(String reservaId) => _rpc('confirmar_llegada', {'p_reserva': reservaId});

  // ===========================================================================
  // Material
  // ===========================================================================
  Future<List<Prestamo>> _misPrestamosVigentes() async {
    final uid = _uid;
    if (uid == null) return [];
    final filas = await db
        .from('prestamos')
        .select()
        .eq('usuario_id', uid)
        .inFilter('estado', ['reservado', 'activo', 'pendienteRevision']);
    final ahora = DateTime.now();
    return filas
        .map(prestamoDe)
        .where((p) => p.estado != EstadoPrestamo.reservado || (p.recogerAntes?.isAfter(ahora) ?? false))
        .toList();
  }

  @override
  Stream<List<MaterialVista>> watchCatalogo() => _vigilar({'recursos', 'prestamos'}, () async {
        if (_uid == null) return <MaterialVista>[];
        final resultados = await Future.wait<dynamic>([
          db.from('recursos').select().eq('tipo', 'material').eq('activo', true).order('nombre'),
          _misPrestamosVigentes(),
        ]);
        final filas = resultados[0] as List<Map<String, dynamic>>;
        final mios = resultados[1] as List<Prestamo>;
        final porRecurso = {for (final p in mios) p.recursoId: p};
        return filas.map((f) {
          final r = recursoDe(f);
          return MaterialVista(
            recurso: r,
            estado: EstadoMaterial.values.byName(f['estado_material'] as String),
            miPrestamo: porRecurso[r.id],
          );
        }).toList();
      });

  @override
  Stream<List<PrestamoVista>> watchMisPrestamos() => _vigilar({'prestamos'}, () async {
        final mios = await _misPrestamosVigentes();
        if (mios.isEmpty) return <PrestamoVista>[];
        final recursos =
            await db.from('recursos').select().inFilter('id', mios.map((p) => p.recursoId).toSet().toList());
        final porId = {for (final f in recursos) f['id'] as String: recursoDe(f)};
        return [
          for (final p in mios)
            if (porId[p.recursoId] != null) PrestamoVista(prestamo: p, recurso: porId[p.recursoId]!),
        ];
      });

  @override
  Future<void> reservarMaterial(String recursoId) => _rpc('reservar_material', {'p_recurso': recursoId});

  @override
  Future<void> cancelarReservaMaterial(String prestamoId) =>
      _rpc('cancelar_reserva_material', {'p_prestamo': prestamoId});

  @override
  Future<Prestamo> retirarMaterial(String recursoId) async {
    final r = await _rpc('retirar_material', {'p_recurso': recursoId});
    return prestamoDe(Map<String, dynamic>.from(r as Map));
  }

  @override
  Future<void> devolverMaterial(String recursoId) => _rpc('devolver_material', {'p_recurso': recursoId});

  @override
  Stream<List<PrestamoVista>> watchDevolucionesPendientes() => _vigilar({'prestamos'}, () async {
        if (_uid == null) return <PrestamoVista>[];
        final filas = await db
            .from('prestamos')
            .select('*, recurso:recursos(*), usuario:perfiles(*)')
            .eq('estado', 'pendienteRevision')
            .order('devolucion');
        return filas
            .where((f) => f['recurso'] != null)
            .map((f) => PrestamoVista(
                  prestamo: prestamoDe(f),
                  recurso: recursoDe(Map<String, dynamic>.from(f['recurso'] as Map)),
                  usuario: f['usuario'] == null ? null : perfilDe(Map<String, dynamic>.from(f['usuario'] as Map)),
                ))
            .toList();
      });

  @override
  Future<void> confirmarRevision(String prestamoId, {bool conDanos = false, String descripcion = ''}) =>
      _rpc('confirmar_revision', {'p_prestamo': prestamoId, 'p_con_danos': conDanos, 'p_descripcion': descripcion});

  @override
  Future<void> altaMaterial(
          {required String nombre, required String categoria, required String codigo, required String token}) =>
      _rpc('alta_material', {'p_nombre': nombre, 'p_categoria': categoria, 'p_codigo': codigo, 'p_token': token});

  @override
  Future<void> modificarMaterial(String recursoId, {required String nombre, required String categoria}) =>
      _rpc('modificar_material', {'p_recurso': recursoId, 'p_nombre': nombre, 'p_categoria': categoria});

  @override
  Future<void> bajaMaterial(String recursoId) => _rpc('baja_material', {'p_recurso': recursoId});

  @override
  Future<void> registrarIncidenciaMaterial(String recursoId, String descripcion, {String? fotoPath}) async {
    final foto = await _subirFoto(fotoPath);
    await _rpc('registrar_incidencia_material', {'p_recurso': recursoId, 'p_descripcion': descripcion, 'p_foto': foto});
  }

  @override
  String nuevoTokenEtiqueta() => _token('t');

  // ===========================================================================
  // Objetos
  // ===========================================================================
  @override
  Stream<List<ObjetoPersonal>> watchMisObjetos() => _vigilar({'objetos'}, () async {
        final uid = _uid;
        if (uid == null) return <ObjetoPersonal>[];
        final filas = await db.from('objetos').select('*, etiquetas(token)').eq('dueno_id', uid).order('creado');
        return filas.map(objetoDe).toList();
      });

  @override
  String nuevoTokenObjeto() => _token('o');

  @override
  Future<void> registrarObjeto(
          {required String nombre, required String categoria, String? token, String descripcion = ''}) =>
      _rpc('registrar_objeto',
          {'p_nombre': nombre, 'p_categoria': categoria, 'p_token': token, 'p_descripcion': descripcion});

  @override
  Future<void> modificarObjeto(
          String objetoId, {required String nombre, required String categoria, String descripcion = ''}) =>
      _rpc('modificar_objeto',
          {'p_objeto': objetoId, 'p_nombre': nombre, 'p_categoria': categoria, 'p_descripcion': descripcion});

  @override
  Future<void> vincularEtiquetaObjeto(String objetoId, String? token) =>
      _rpc('vincular_etiqueta_objeto', {'p_objeto': objetoId, 'p_token': token});

  @override
  Future<void> eliminarObjeto(String objetoId) => _rpc('eliminar_objeto', {'p_objeto': objetoId});

  @override
  Future<void> marcarPerdido(String objetoId, bool perdido) =>
      _rpc('marcar_perdido', {'p_objeto': objetoId, 'p_perdido': perdido});

  @override
  Future<FichaPublica?> fichaPublica(String token) async {
    final r = await _rpc('ficha_publica', {'p_token': token}, false);
    if (r == null) return null;
    return fichaDe(Map<String, dynamic>.from(r as Map));
  }

  @override
  Future<void> avisarDueno(String token, String mensaje) =>
      _rpc('avisar_dueno', {'p_token': token, 'p_mensaje': mensaje});

  @override
  Stream<List<ObjetoEncontrado>> watchEncontrados() => _vigilar({'encontrados'}, () async {
        if (_uid == null) return <ObjetoEncontrado>[];
        final filas =
            await db.from('encontrados').select().eq('entregado', false).order('fecha', ascending: false);
        return filas.map(encontradoDe).toList();
      });

  @override
  Future<void> publicarEncontrado({required String categoria, required String descripcion, required String lugar}) =>
      _rpc('publicar_encontrado', {'p_categoria': categoria, 'p_descripcion': descripcion, 'p_lugar': lugar});

  @override
  Future<void> marcarEntregado(String encontradoId) => _rpc('marcar_entregado', {'p_encontrado': encontradoId});

  // ===========================================================================
  // Estudio
  // ===========================================================================
  Future<List<SesionEstudio>> _misSesiones(String uid) async {
    final filas =
        await db.from('sesiones_estudio').select().eq('usuario_id', uid).order('inicio', ascending: false).limit(500);
    return filas.map(sesionDe).toList();
  }

  @override
  Stream<EstadisticasEstudio> watchEstadisticas() => _vigilar({'sesiones_estudio'}, () async {
        final uid = _uid;
        if (uid == null) return calcularEstadisticas(const [], DateTime.now());
        return calcularEstadisticas(await _misSesiones(uid), DateTime.now());
      });

  @override
  Stream<List<EntradaRanking>> watchRanking() => _vigilar({'sesiones_estudio', 'perfiles'}, () async {
        if (_uid == null) return <EntradaRanking>[];
        final filas = await _rpc('ranking_semanal', null, false) as List;
        return filas.map((f) {
          final m = Map<String, dynamic>.from(f as Map);
          return EntradaRanking(
            nombre: m['nombre'] as String,
            minutos: (m['minutos'] as num).toInt(),
            soyYo: m['soy_yo'] == true,
          );
        }).toList();
      });

  @override
  Future<void> registrarSesion(int minutos, {bool pomodoro = false}) =>
      _rpc('registrar_sesion', {'p_minutos': minutos, 'p_pomodoro': pomodoro});

  @override
  Future<void> iniciarDescansoPomodoro(String reservaId) =>
      _rpc('iniciar_descanso_pomodoro', {'p_reserva': reservaId});

  @override
  Future<void> terminarDescansoPomodoro(String reservaId) =>
      _rpc('terminar_descanso_pomodoro', {'p_reserva': reservaId});

  @override
  Future<RecomendacionesHora?> mejorHora() async {
    final filas = await _rpc('ocupacion_historica', null, false) as List;
    if (filas.isEmpty) return null;
    final ocupacion = <String, Map<int, double>>{};
    for (final f in filas) {
      final m = Map<String, dynamic>.from(f as Map);
      ocupacion.putIfAbsent(m['zona'] as String, () => {})[(m['hora'] as num).toInt()] =
          (m['ocupacion'] as num).toDouble();
    }
    final ahora = DateTime.now();
    final candidatas = <Recomendacion>[];
    ocupacion.forEach((zona, horas) {
      horas.forEach((h, occ) {
        if (ahora.hour >= 21 || h >= ahora.hour) {
          candidatas.add(Recomendacion(zona: zona, hora: h, probabilidadLibre: 1 - occ));
        }
      });
    });
    candidatas.sort((a, b) => b.probabilidadLibre.compareTo(a.probabilidadLibre));
    return RecomendacionesHora(mejores: candidatas.take(3).toList(), ocupacion: ocupacion);
  }

  @override
  Stream<List<AlertaHueco>> watchMisAlertas() => _vigilar({'alertas'}, () async {
        final uid = _uid;
        if (uid == null) return <AlertaHueco>[];
        final filas = await db
            .from('alertas')
            .select()
            .eq('usuario_id', uid)
            .eq('activa', true)
            .gt('hasta', _iso(DateTime.now()));
        return filas.map(alertaDe).toList();
      });

  @override
  Future<void> suscribirAlerta(String zona, Set<Caracteristica> filtros) =>
      _rpc('suscribir_alerta', {'p_zona': zona, 'p_filtros': filtros.map((c) => c.name).toList()});

  @override
  Future<void> cancelarAlerta(String alertaId) => _rpc('cancelar_alerta', {'p_alerta': alertaId});

  // ===========================================================================
  // Gestión
  // ===========================================================================
  @override
  Future<void> bloquearPuesto(String recursoId, String motivo, DateTime hasta) =>
      _rpc('bloquear_puesto', {'p_recurso': recursoId, 'p_motivo': motivo, 'p_hasta': _iso(hasta)});

  @override
  Future<void> desbloquearPuesto(String recursoId) => _rpc('desbloquear_puesto', {'p_recurso': recursoId});

  @override
  Stream<ResumenOcupacion> watchResumenOcupacion() => _vigilar({'recursos', 'incidencias'}, () async {
        if (_uid == null || !(_perfil?.esPersonal ?? false)) {
          return const ResumenOcupacion(
            ocupacionEfectiva: 0,
            tasaNoShow: 0,
            conversion: 0,
            abandonoPausas: 0,
            ocupacionActualPorZona: {},
            ocupacionPorFranja: {},
            incidenciasAbiertas: 0,
            reservasAnalizadas: 0,
          );
        }
        final j = Map<String, dynamic>.from(await _rpc('resumen_ocupacion', null, false) as Map);
        double d(Object? v) => (v as num?)?.toDouble() ?? 0;
        final zonas = Map<String, dynamic>.from((j['ocupacion_actual_por_zona'] as Map?) ?? const {});
        final franjas = Map<String, dynamic>.from((j['ocupacion_por_franja'] as Map?) ?? const {});
        final porFranja = <int, double>{for (final e in franjas.entries) int.parse(e.key): d(e.value)};
        return ResumenOcupacion(
          ocupacionEfectiva: d(j['ocupacion_efectiva']),
          tasaNoShow: d(j['tasa_no_show']),
          conversion: d(j['conversion']),
          abandonoPausas: d(j['abandono_pausas']),
          ocupacionActualPorZona: {for (final e in zonas.entries) e.key: d(e.value)},
          ocupacionPorFranja: Map.fromEntries(porFranja.entries.toList()..sort((a, b) => a.key.compareTo(b.key))),
          incidenciasAbiertas: (j['incidencias_abiertas'] as num?)?.toInt() ?? 0,
          reservasAnalizadas: (j['reservas_analizadas'] as num?)?.toInt() ?? 0,
        );
      });

  @override
  Future<void> rellenarMapaDemo() => _rpc('demo_rellenar_mapa');

  @override
  Future<void> setHorario(int aperturaMin, int cierreMin) async {
    String hora(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
    await _rpc('set_horario', {'p_apertura': hora(aperturaMin), 'p_cierre': hora(cierreMin)});
    await _cargarAjustes();
  }

  @override
  Future<void> vincularEtiqueta(String recursoId, String token) =>
      _rpc('vincular_etiqueta', {'p_recurso': recursoId, 'p_token': token});
}
