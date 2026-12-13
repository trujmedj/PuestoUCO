-- PuestoUCO · 6. Datos de demostración
-- Cuentas del equipo y del personal (contraseña inicial «puestouco": cambiadla),
-- 72 puestos, 4 salas, 9 objetos de préstamo, objetos personales, incidencias
-- y 4 semanas de histórico anónimo para los KPI y «¿Cuándo voy?».

-- ---------------------------------------------------------------------------
-- Utilidades de demo
-- ---------------------------------------------------------------------------
create or replace function privado.crear_usuario_demo(p_email text, p_nombre text, p_pass text, p_rol text default 'estudiante')
returns uuid language plpgsql set search_path = '' as $$
declare v_id uuid;
begin
  select id into v_id from auth.users where email = p_email;
  if v_id is not null then return v_id; end if;
  v_id := gen_random_uuid();
  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    email_change_token_current, phone_change, phone_change_token, reauthentication_token,
    is_sso_user, is_anonymous)
  values (
    '00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', p_email,
    extensions.crypt(p_pass, extensions.gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}', jsonb_build_object('nombre', p_nombre), now(), now(),
    '', '', '', '', '', '', '', '', false, false);
  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (v_id::text, v_id, jsonb_build_object('sub', v_id::text, 'email', p_email, 'email_verified', true),
          'email', now(), now(), now());
  update public.perfiles set rol = p_rol, ranking_visible = (p_rol = 'estudiante') where id = v_id;
  return v_id;
end $$;

-- Rellena el mapa con ocupación aleatoria anónima (para las demos).
create or replace function privado.simular_ocupacion()
returns void language plpgsql set search_path = '' as $$
declare
  p record;
  x double precision;
  ci timestamptz;
begin
  delete from public.reservas where usuario_id is null and estado in ('reservado', 'ocupado', 'pausado');
  for p in select id, codigo from public.recursos
            where tipo = 'puesto' and activo and codigo not in ('B-14', 'A-07')
              and (bloqueo is null or not bloqueo @> now())
              and not exists (select 1 from public.reservas r where r.recurso_id = recursos.id
                                and r.estado in ('reservado', 'ocupado', 'pausado') and r.periodo @> now()) loop
    x := random();
    if x < 0.32 then
      ci := now() - make_interval(mins => 20 + floor(random() * 90)::int);
      insert into public.reservas (recurso_id, tipo, periodo, estado, creada, check_in)
      values (p.id, 'puesto', tstzrange(ci, ci + make_interval(mins => 150 + floor(random() * 60)::int)), 'ocupado', ci, ci);
    elsif x < 0.42 then
      ci := now() - make_interval(mins => floor(random() * 4)::int);
      insert into public.reservas (recurso_id, tipo, periodo, estado, creada)
      values (p.id, 'puesto', tstzrange(ci, ci + interval '2 hours'), 'reservado', ci);
    elsif x < 0.50 then
      ci := now() - interval '1 hour';
      insert into public.reservas (recurso_id, tipo, periodo, estado, creada, check_in, pausas_usadas, pausa_hasta)
      values (p.id, 'puesto', tstzrange(ci, ci + interval '3 hours'), 'pausado', ci, ci, 1,
              now() + make_interval(mins => 10 + floor(random() * 15)::int));
    end if;
  end loop;
  for p in select id from public.recursos where activo loop
    perform privado.refrescar_recurso(p.id);
  end loop;
end $$;

-- RPC para el personal: rellenar el mapa antes de una demo.
create or replace function public.demo_rellenar_mapa()
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform privado.requerir_personal();
  perform privado.simular_ocupacion();
end $$;
revoke execute on function public.demo_rellenar_mapa() from public, anon;
grant execute on function public.demo_rellenar_mapa() to authenticated;

-- ---------------------------------------------------------------------------
-- Datos
-- ---------------------------------------------------------------------------
do $$
declare
  v_carlos uuid; v_sergio uuid; v_jose uuid; v_antonio uuid; v_jorge uuid; v_personal uuid;
  v_id uuid;
  z text; n int; f int; c int;
  d int; dia date; ini timestamptz; min int;
begin
  perform setseed(0.42);

  -- Cuentas
  v_carlos   := privado.crear_usuario_demo('i22mohic@uco.es', 'Carlos Montero Hidalgo', 'puestouco');
  v_sergio   := privado.crear_usuario_demo('i22sagus@uco.es', 'Sergio Sampedro Guerrero', 'puestouco');
  v_jose     := privado.crear_usuario_demo('i22trmej@uco.es', 'José Trujillo Medina', 'puestouco');
  v_antonio  := privado.crear_usuario_demo('i22mamua@uco.es', 'Antonio Matas Muñoz', 'puestouco');
  v_jorge    := privado.crear_usuario_demo('i82govij@uco.es', 'Jorge González Vidal', 'puestouco');
  v_personal := privado.crear_usuario_demo('biblioteca@uco.es', 'Personal de Biblioteca', 'puestouco', 'personal');

  -- Puestos: zonas A (planta 1), B y C (planta 2), 24 por zona en 4 filas x 6.
  foreach z in array array['A', 'B', 'C'] loop
    for n in 1..24 loop
      f := (n - 1) / 6;
      c := (n - 1) % 6;
      insert into public.recursos (tipo, codigo, nombre, zona, planta, fila, columna, caracteristicas)
      values ('puesto', z || '-' || lpad(n::text, 2, '0'), 'Puesto ' || z || '-' || lpad(n::text, 2, '0'), z,
              case when z = 'A' then 'Planta 1' else 'Planta 2' end, f, c,
              array_remove(array[
                case when c % 2 = 0 or n % 5 = 0 then 'enchufe' end,
                case when z = 'C' or f = 3 then 'silencio' end,
                case when n <= 2 then 'accesible' end], null))
      returning id into v_id;
      insert into public.etiquetas (token, recurso_id) values ('tok' || lower(z) || lpad(n::text, 2, '0'), v_id);
    end loop;
  end loop;

  -- Salas de grupo
  for n in 1..4 loop
    insert into public.recursos (tipo, codigo, nombre, planta, capacidad, caracteristicas)
    values ('sala', 'SALA-' || n, 'Sala de grupo ' || n, 'Planta 1', (array[4, 6, 6, 8])[n],
            case when n = 4 then array['enchufe', 'accesible'] else array['enchufe'] end)
    returning id into v_id;
    insert into public.etiquetas (token, recurso_id) values ('toksala' || n, v_id);
  end loop;

  -- Material de préstamo
  insert into public.recursos (tipo, codigo, nombre, categoria, planta)
  values ('material', 'MAT-021', 'Portátil Dell 14"', 'portatiles', 'Mostrador planta baja'),
         ('material', 'MAT-022', 'Portátil Lenovo 15"', 'portatiles', 'Mostrador planta baja'),
         ('material', 'MAT-008', 'Calculadora Casio', 'calculadoras', 'Mostrador planta baja'),
         ('material', 'MAT-009', 'Calculadora gráfica', 'calculadoras', 'Mostrador planta baja'),
         ('material', 'MAT-034', 'Auriculares', 'auriculares', 'Mostrador planta baja'),
         ('material', 'MAT-017', 'Cargador USB-C', 'cargadores', 'Mostrador planta baja'),
         ('material', 'MAT-018', 'Cargador de portátil', 'cargadores', 'Mostrador planta baja'),
         ('material', 'MAT-040', 'Alargador 3 m', 'cables', 'Mostrador planta baja'),
         ('material', 'MAT-041', 'Cable HDMI', 'cables', 'Mostrador planta baja');
  insert into public.etiquetas (token, recurso_id)
  select 'tokmat' || substr(codigo, 5), id from public.recursos where tipo = 'material';

  -- Préstamos anónimos: uno reservado, uno prestado y uno retrasado.
  insert into public.prestamos (recurso_id, estado, recoger_antes)
  select id, 'reservado', now() + interval '25 minutes' from public.recursos where codigo = 'MAT-008';
  insert into public.prestamos (recurso_id, estado, inicio, plazo)
  select id, 'activo', now() - interval '1 hour', now() + interval '3 hours' from public.recursos where codigo = 'MAT-034';
  insert into public.prestamos (recurso_id, estado, inicio, plazo)
  select id, 'activo', now() - interval '6 hours', now() - interval '2 hours' from public.recursos where codigo = 'MAT-017';

  -- Incidencias abiertas
  insert into public.incidencias (recurso_id, tipo, descripcion, utilizable, confirmaciones, apertura)
  select id, 'silla', 'La silla cojea.', true, 1, now() - interval '3 hours' from public.recursos where codigo = 'A-07';
  insert into public.incidencias (recurso_id, tipo, descripcion, utilizable, confirmaciones, apertura)
  select id, 'enchufe', 'El enchufe de la mesa no da corriente.', false, 2, now() - interval '1 hour'
    from public.recursos where codigo = 'B-03';
  insert into public.incidencias (recurso_id, tipo, descripcion, utilizable, apertura)
  select id, 'material', 'Cable pelado junto a la clavija.', false, now() - interval '1 day'
    from public.recursos where codigo = 'MAT-040';
  update public.recursos set en_mantenimiento = true where codigo = 'MAT-040';

  -- Objetos personales
  insert into public.objetos (dueno_id, nombre, categoria, descripcion)
  values (v_carlos, 'Mochila azul', 'mochila', 'Mochila azul marino con llavero de la UCO.') returning id into v_id;
  insert into public.etiquetas (token, objeto_id) values ('tokomochila', v_id);
  insert into public.objetos (dueno_id, nombre, categoria) values (v_carlos, 'Auriculares', 'auriculares') returning id into v_id;
  insert into public.etiquetas (token, objeto_id) values ('tokoauriculares', v_id);
  insert into public.objetos (dueno_id, nombre, categoria) values (v_carlos, 'Portátil', 'portatil') returning id into v_id;
  insert into public.etiquetas (token, objeto_id) values ('tokoportatil', v_id);
  insert into public.objetos (dueno_id, nombre, categoria, descripcion, perdido)
  values (v_jose, 'Estuche negro', 'estuche', 'Estuche negro con bolis de colores.', true) returning id into v_id;
  insert into public.etiquetas (token, objeto_id) values ('tokoestuche', v_id);

  insert into public.encontrados (categoria, descripcion, lugar, fecha)
  values ('botella', 'Botella de agua azul', 'Zona B, mesa B-08', now() - interval '5 hours'),
         ('llaves', 'Llaves con llavero rojo', 'Mostrador de préstamo', now() - interval '1 day');

  -- Histórico anónimo de 4 semanas (franjas de 2 h sin solapes por puesto).
  insert into public.reservas (usuario_id, recurso_id, tipo, periodo, estado, creada, check_in, pausas_usadas, motivo, fin_real)
  select null, b.id, 'puesto', tstzrange(b.ini, b.ini + b.dur),
         case when b.ry < 0.08 or b.rz < 0.10 then 'liberada' else 'finalizada' end,
         b.ini - interval '1 hour',
         case when b.ry < 0.08 then null else b.ini + make_interval(mins => floor(b.rw * 10)::int) end,
         case when b.ry < 0.08 then 0 when b.rz < 0.10 then 1 else floor(b.rw * 2)::int end,
         case when b.ry < 0.08 then 'noShow' when b.rz < 0.10 then 'pausaVencida' else 'finTiempo' end,
         case when b.ry < 0.08 then b.ini + interval '15 minutes'
              when b.rz < 0.10 then b.ini + b.dur - interval '30 minutes'
              else b.ini + b.dur end
    from (
      select q.id, q.zona, q.rx, q.ry, q.rz, q.rw, q.hh,
             ((privado.hoy() - q.dd)::timestamp + make_interval(hours => q.hh, mins => case when q.rw < 0.5 then 0 else 30 end))
               at time zone 'Europe/Madrid' as ini,
             make_interval(mins => case when q.rw < 0.5 then 60 else 90 end) as dur,
             extract(isodow from privado.hoy() - q.dd) >= 6 as finde
        from (select rc.id, rc.zona, gd.dd, gh.hh, random() as rx, random() as ry, random() as rz, random() as rw
                from public.recursos rc
               cross join generate_series(1, 28) as gd(dd)
               cross join generate_series(8, 18, 2) as gh(hh)
               where rc.tipo = 'puesto') q
    ) b
   where b.rx < (case when b.finde then 0.25 else 0.7 end)
              * (case when b.zona = 'B' then 1.0 else 0.8 end)
              * (case when b.hh between 10 and 12 or b.hh between 16 and 18 then 1.0 else 0.6 end);

  -- Historial y estudio de Carlos: racha de 6 días y un no-show hace 9 días.
  for d in 1..6 loop
    dia := privado.hoy() - d;
    ini := (dia + make_interval(hours => case when d % 2 = 0 then 8 else 10 end, mins => 30))::timestamp at time zone 'Europe/Madrid';
    min := 90 + (d * 37) % 120;
    insert into public.reservas (usuario_id, recurso_id, tipo, periodo, estado, creada, check_in, pausas_usadas, motivo, fin_real)
    select v_carlos, id, 'puesto', tstzrange(ini, ini + make_interval(mins => min + 20)), 'finalizada',
           ini - interval '2 hours', ini, d % 2, 'usuario', ini + make_interval(mins => min)
      from public.recursos where codigo = 'B-' || (10 + d);
    insert into public.sesiones_estudio (usuario_id, inicio, minutos) values (v_carlos, ini, min);
  end loop;
  ini := ((privado.hoy() - 9) + interval '17 hours')::timestamp at time zone 'Europe/Madrid';
  insert into public.reservas (usuario_id, recurso_id, tipo, periodo, estado, creada, motivo, fin_real)
  select v_carlos, id, 'puesto', tstzrange(ini, ini + interval '2 hours'), 'liberada', ini - interval '3 hours',
         'noShow', ini + interval '15 minutes'
    from public.recursos where codigo = 'A-03';
  insert into public.strikes (usuario_id, fecha, motivo, recurso_codigo) values (v_carlos, ini + interval '15 minutes', 'noShow', 'A-03');

  -- Estudio de los compañeros esta semana (ranking).
  insert into public.sesiones_estudio (usuario_id, inicio, minutos)
  values (v_sergio, now() - interval '1 day', 240), (v_jose, now() - interval '1 day', 410),
         (v_antonio, now() - interval '1 day', 330), (v_jorge, now() - interval '1 day', 180);

  insert into public.avisos (usuario_id, titulo, cuerpo)
  values (v_carlos, 'Bienvenido a PuestoUCO',
          'Toca el botón central para escanear la etiqueta de un puesto, sala o material.');

  -- Ocupación actual y sala 2 ocupada por otro grupo.
  perform privado.simular_ocupacion();
  insert into public.reservas (recurso_id, tipo, periodo, estado, creada, check_in, quorum)
  select id, 'sala', tstzrange(now() - interval '40 minutes', now() + interval '80 minutes'), 'ocupado',
         now() - interval '40 minutes', now() - interval '40 minutes', 2
    from public.recursos where codigo = 'SALA-2';
  for v_id in select id from public.recursos loop
    perform privado.refrescar_recurso(v_id);
  end loop;
end $$;
