part of 'fake_backend.dart';

/// Contraseña de todas las cuentas de demostración.
const contrasenaDemo = 'puestouco';

/// Datos de demostración: equipo, puestos, salas, material, objetos e
/// histórico de 4 semanas para los KPI y la recomendación de mejor hora.
void _sembrarDatosDemo(_FakeBase b) {
  final t = b.ahora();
  final hoy = inicioDia(t);
  final rnd = Random(42);

  // ---------------- Usuarios ----------------
  void usuario(String id, String nombre, String email, {Rol rol = Rol.estudiante, bool ranking = true}) {
    b.perfiles[id] = Perfil(id: id, nombre: nombre, email: email, rol: rol, rankingVisible: ranking);
    b.contrasenas[email] = contrasenaDemo;
  }

  usuario('u_carlos', 'Carlos Montero Hidalgo', 'i22mohic@uco.es');
  usuario('u_sergio', 'Sergio Sampedro Guerrero', 'i22sagus@uco.es');
  usuario('u_jose', 'José Trujillo Medina', 'i22trmej@uco.es');
  usuario('u_antonio', 'Antonio Matas Muñoz', 'i22mamua@uco.es');
  usuario('u_jorge', 'Jorge González Vidal', 'i82govij@uco.es');
  usuario('u_personal', 'Personal de Biblioteca', 'biblioteca@uco.es', rol: Rol.personal, ranking: false);
  const nombresExtra = [
    'Lucía Pérez', 'Marta Ruiz', 'Pablo Gómez', 'Elena Díaz', 'Javier Moreno',
    'Laura Romero', 'Daniel Navarro', 'Sara Torres', 'Álvaro Ramos', 'Paula Gil',
    'Hugo Serrano', 'Carmen Molina', 'Adrián Ortega', 'Irene Castro', 'Mario Rubio',
    'Nerea Marín', 'Raúl Sanz', 'Alba Iglesias', 'Iván Medina', 'Claudia Garrido',
  ];
  final extras = <String>[];
  for (var i = 0; i < nombresExtra.length; i++) {
    final id = 'u_e$i';
    extras.add(id);
    usuario(id, nombresExtra[i], 'e${i + 1}@uco.es', ranking: i < 6);
  }

  // ---------------- Puestos ----------------
  for (final zona in ['A', 'B', 'C']) {
    for (var n = 1; n <= 24; n++) {
      final codigo = '$zona-${dosCifras(n)}';
      final fila = (n - 1) ~/ 6;
      final col = (n - 1) % 6;
      final car = <Caracteristica>{
        if (col.isEven || n % 5 == 0) Caracteristica.enchufe,
        if (zona == 'C' || fila == 3) Caracteristica.silencio,
        if (n <= 2) Caracteristica.accesible,
      };
      b.recursos['p_$codigo'] = Recurso(
        id: 'p_$codigo',
        tipo: TipoRecurso.puesto,
        codigo: codigo,
        nombre: 'Puesto $codigo',
        token: 'tok${codigo.replaceAll('-', '').toLowerCase()}',
        zona: zona,
        planta: zona == 'A' ? 'Planta 1' : 'Planta 2',
        fila: fila,
        columna: col,
        caracteristicas: car,
      );
    }
  }

  // ---------------- Salas ----------------
  const capacidades = [4, 6, 6, 8];
  for (var i = 1; i <= 4; i++) {
    b.recursos['s_$i'] = Recurso(
      id: 's_$i',
      tipo: TipoRecurso.sala,
      codigo: 'SALA-$i',
      nombre: 'Sala de grupo $i',
      token: 'toksala$i',
      planta: 'Planta 1',
      capacidad: capacidades[i - 1],
      caracteristicas: {Caracteristica.enchufe, if (i == 4) Caracteristica.accesible},
    );
  }

  // ---------------- Material ----------------
  void material(String num, String nombre, String categoria) {
    b.recursos['m_$num'] = Recurso(
      id: 'm_$num',
      tipo: TipoRecurso.material,
      codigo: 'MAT-$num',
      nombre: nombre,
      token: 'tokmat$num',
      categoria: categoria,
      planta: 'Mostrador planta baja',
    );
  }

  material('021', 'Portátil Dell 14"', 'portatiles');
  material('022', 'Portátil Lenovo 15"', 'portatiles');
  material('008', 'Calculadora Casio', 'calculadoras');
  material('009', 'Calculadora gráfica', 'calculadoras');
  material('034', 'Auriculares', 'auriculares');
  material('017', 'Cargador USB-C', 'cargadores');
  material('018', 'Cargador de portátil', 'cargadores');
  material('040', 'Alargador 3 m', 'cables');
  material('041', 'Cable HDMI', 'cables');

  // ---------------- Histórico de 4 semanas ----------------
  final puestos = b.recursos.values.where((r) => r.tipo == TipoRecurso.puesto).toList();
  for (var d = 28; d >= 1; d--) {
    final dia = DateTime(hoy.year, hoy.month, hoy.day - d);
    final finde = dia.weekday >= 6;
    for (final p in puestos) {
      // Más demanda entre semana y en la zona B.
      final probabilidad = (finde ? 0.25 : 0.7) * (p.zona == 'B' ? 1.0 : 0.8);
      var hora = 8 + rnd.nextInt(3);
      while (hora < 20) {
        if (rnd.nextDouble() < probabilidad) {
          final inicio = DateTime(dia.year, dia.month, dia.day, hora, rnd.nextBool() ? 0 : 30);
          final dur = Duration(minutes: 60 + rnd.nextInt(5) * 30);
          final fin = inicio.add(dur);
          final noShow = rnd.nextDouble() < 0.08;
          final uid = extras[rnd.nextInt(extras.length)];
          final checkIn = noShow ? null : inicio.add(Duration(minutes: rnd.nextInt(10)));
          final pausas = noShow ? 0 : rnd.nextInt(2);
          final abandono = !noShow && pausas > 0 && rnd.nextDouble() < 0.15;
          final finReal = noShow ? inicio.add(const Duration(minutes: 15)) : (abandono ? fin.subtract(const Duration(minutes: 30)) : fin);
          final id = b.nuevoId('rh');
          b.reservas[id] = Reserva(
            id: id,
            usuarioId: uid,
            recursoId: p.id,
            tipo: TipoRecurso.puesto,
            periodo: Periodo(inicio, fin),
            estado: noShow ? EstadoReserva.liberada : (abandono ? EstadoReserva.liberada : EstadoReserva.finalizada),
            creada: inicio.subtract(const Duration(hours: 1)),
            checkIn: checkIn,
            pausasUsadas: pausas,
            motivo: noShow
                ? MotivoLiberacion.noShow
                : (abandono ? MotivoLiberacion.pausaVencida : MotivoLiberacion.finTiempo),
            finReal: finReal,
          );
          if (checkIn != null) {
            b.sesiones.add(SesionEstudio(
                usuarioId: uid, inicio: checkIn, minutos: finReal.difference(checkIn).inMinutes));
          }
          hora = fin.hour + 1 + rnd.nextInt(2);
        } else {
          hora += 1 + rnd.nextInt(2);
        }
      }
    }
  }

  // Historial y estudio de Carlos: racha de 6 días y un no-show reciente.
  for (var d = 6; d >= 1; d--) {
    final dia = DateTime(hoy.year, hoy.month, hoy.day - d);
    final inicio = DateTime(dia.year, dia.month, dia.day, d.isEven ? 8 : 10, 30);
    final minutos = 90 + (d * 37) % 120;
    final id = b.nuevoId('rc');
    final puesto = 'p_B-${dosCifras(10 + d)}';
    b.reservas[id] = Reserva(
      id: id,
      usuarioId: 'u_carlos',
      recursoId: puesto,
      tipo: TipoRecurso.puesto,
      periodo: Periodo(inicio, inicio.add(Duration(minutes: minutos + 20))),
      estado: EstadoReserva.finalizada,
      creada: inicio.subtract(const Duration(hours: 2)),
      checkIn: inicio,
      pausasUsadas: d % 2,
      motivo: MotivoLiberacion.usuario,
      finReal: inicio.add(Duration(minutes: minutos)),
    );
    b.sesiones.add(SesionEstudio(usuarioId: 'u_carlos', inicio: inicio, minutos: minutos));
  }
  final diaNoShow = DateTime(hoy.year, hoy.month, hoy.day - 9, 17);
  final idNs = b.nuevoId('rc');
  b.reservas[idNs] = Reserva(
    id: idNs,
    usuarioId: 'u_carlos',
    recursoId: 'p_A-03',
    tipo: TipoRecurso.puesto,
    periodo: Periodo(diaNoShow, diaNoShow.add(const Duration(hours: 2))),
    estado: EstadoReserva.liberada,
    creada: diaNoShow.subtract(const Duration(hours: 3)),
    motivo: MotivoLiberacion.noShow,
    finReal: diaNoShow.add(const Duration(minutes: 15)),
  );
  b.strikes.add(Strike(
      usuarioId: 'u_carlos',
      fecha: diaNoShow.add(const Duration(minutes: 15)),
      motivo: MotivoStrike.noShow,
      recursoCodigo: 'A-03'));
  // Compañeros con estudio esta semana para el ranking.
  const otros = {'u_sergio': 240, 'u_jose': 410, 'u_antonio': 330, 'u_jorge': 180};
  otros.forEach((uid, min) {
    b.sesiones.add(SesionEstudio(
        usuarioId: uid, inicio: hoy.subtract(const Duration(days: 1, hours: -10)), minutos: min));
  });

  // ---------------- Ocupación actual ----------------
  for (final p in puestos) {
    if (p.codigo == 'B-14' || p.codigo == 'A-07') continue; // libres para la demo
    final x = rnd.nextDouble();
    if (x > 0.5) continue;
    final uid = extras[rnd.nextInt(extras.length)];
    final id = b.nuevoId('ra');
    if (x < 0.32) {
      final ci = t.subtract(Duration(minutes: 20 + rnd.nextInt(90)));
      b.reservas[id] = Reserva(
        id: id,
        usuarioId: uid,
        recursoId: p.id,
        tipo: TipoRecurso.puesto,
        periodo: Periodo(ci, ci.add(Duration(minutes: 150 + rnd.nextInt(60)))),
        estado: EstadoReserva.ocupado,
        creada: ci.subtract(const Duration(minutes: 5)),
        checkIn: ci,
      );
    } else if (x < 0.42) {
      final ini = t.subtract(Duration(minutes: rnd.nextInt(5)));
      b.reservas[id] = Reserva(
        id: id,
        usuarioId: uid,
        recursoId: p.id,
        tipo: TipoRecurso.puesto,
        periodo: Periodo(ini, ini.add(const Duration(hours: 2))),
        estado: EstadoReserva.reservado,
        creada: ini,
      );
    } else {
      final ci = t.subtract(const Duration(minutes: 60));
      b.reservas[id] = Reserva(
        id: id,
        usuarioId: uid,
        recursoId: p.id,
        tipo: TipoRecurso.puesto,
        periodo: Periodo(ci, ci.add(const Duration(hours: 3))),
        estado: EstadoReserva.pausado,
        creada: ci,
        checkIn: ci,
        pausasUsadas: 1,
        pausaHasta: t.add(Duration(minutes: 10 + rnd.nextInt(15))),
      );
    }
  }

  // Sala 2 ocupada por otro grupo ahora mismo.
  final idSala = b.nuevoId('rs');
  final iniSala = t.subtract(const Duration(minutes: 40));
  b.reservas[idSala] = Reserva(
    id: idSala,
    usuarioId: 'u_e3',
    recursoId: 's_2',
    tipo: TipoRecurso.sala,
    periodo: Periodo(iniSala, iniSala.add(const Duration(hours: 2))),
    estado: EstadoReserva.ocupado,
    creada: iniSala,
    checkIn: iniSala,
    quorum: 2,
  );
  b.miembros.addAll([
    MiembroGrupo(reservaId: idSala, usuarioId: 'u_e3', nombre: 'Elena Díaz', email: 'e4@uco.es',
        estado: EstadoMiembro.llegado, organizador: true, llegada: iniSala),
    MiembroGrupo(reservaId: idSala, usuarioId: 'u_e4', nombre: 'Javier Moreno', email: 'e5@uco.es',
        estado: EstadoMiembro.llegado, llegada: iniSala),
  ]);

  // ---------------- Préstamos ----------------
  b.prestamos['pr_1'] = Prestamo(
    id: 'pr_1', recursoId: 'm_008', usuarioId: 'u_e5', estado: EstadoPrestamo.reservado,
    creado: t, recogerAntes: t.add(const Duration(minutes: 25)),
  );
  b.prestamos['pr_2'] = Prestamo(
    id: 'pr_2', recursoId: 'm_034', usuarioId: 'u_e6', estado: EstadoPrestamo.activo,
    creado: t.subtract(const Duration(hours: 1)),
    inicio: t.subtract(const Duration(hours: 1)), plazo: t.add(const Duration(hours: 3)),
  );
  b.prestamos['pr_3'] = Prestamo(
    id: 'pr_3', recursoId: 'm_017', usuarioId: 'u_e7', estado: EstadoPrestamo.activo,
    creado: t.subtract(const Duration(hours: 6)),
    inicio: t.subtract(const Duration(hours: 6)), plazo: t.subtract(const Duration(hours: 2)),
  );
  b.recursos['m_040'] = b.recursos['m_040']!.copyWith(enMantenimiento: true);

  // ---------------- Incidencias ----------------
  b.incidencias['in_1'] = Incidencia(
    id: 'in_1', recursoId: 'p_A-07', tipo: TipoIncidencia.silla,
    apertura: t.subtract(const Duration(hours: 3)), descripcion: 'La silla cojea.',
    utilizable: true, confirmaciones: 1, reportantes: {'u_e1'},
  );
  b.incidencias['in_2'] = Incidencia(
    id: 'in_2', recursoId: 'p_B-03', tipo: TipoIncidencia.enchufe,
    apertura: t.subtract(const Duration(hours: 1)), descripcion: 'El enchufe de la mesa no da corriente.',
    utilizable: false, confirmaciones: 2, reportantes: {'u_e2', 'u_e8'},
  );
  b.incidencias['in_3'] = Incidencia(
    id: 'in_3', recursoId: 'm_040', tipo: TipoIncidencia.material,
    apertura: t.subtract(const Duration(days: 1)), descripcion: 'Cable pelado junto a la clavija.',
    utilizable: false, reportantes: {'u_personal'},
  );

  // ---------------- Objetos ----------------
  void objeto(String id, String dueno, String nombre, String categoria, {bool perdido = false, String desc = ''}) {
    b.objetos[id] = ObjetoPersonal(
      id: id, duenoId: dueno, nombre: nombre, categoria: categoria,
      token: 'tok${id.replaceAll('_', '')}', perdido: perdido, descripcion: desc,
    );
  }

  objeto('o_mochila', 'u_carlos', 'Mochila azul', 'mochila', desc: 'Mochila azul marino con llavero de la UCO.');
  objeto('o_auriculares', 'u_carlos', 'Auriculares', 'auriculares');
  objeto('o_portatil', 'u_carlos', 'Portátil', 'portatil');
  objeto('o_estuche', 'u_jose', 'Estuche negro', 'estuche', perdido: true, desc: 'Estuche negro con bolis de colores.');

  b.encontrados['en_1'] = ObjetoEncontrado(
      id: 'en_1', categoria: 'botella', descripcion: 'Botella de agua azul',
      lugar: 'Zona B, mesa B-08', fecha: t.subtract(const Duration(hours: 5)));
  b.encontrados['en_2'] = ObjetoEncontrado(
      id: 'en_2', categoria: 'llaves', descripcion: 'Llaves con llavero rojo',
      lugar: 'Mostrador de préstamo', fecha: t.subtract(const Duration(days: 1)));

  b.avisar('u_carlos', 'Bienvenido a PuestoUCO',
      'Toca el botón central para escanear la etiqueta de un puesto, sala o material.');
}
