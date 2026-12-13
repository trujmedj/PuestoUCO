-- PuestoUCO · 3. Funciones auxiliares (esquema privado, no expuesto en la API)

create schema if not exists privado;
revoke all on schema privado from public, anon, authenticated;

create or replace function privado.uid()
returns uuid language plpgsql stable set search_path = '' as $$
declare v uuid := auth.uid();
begin
  if v is null then raise exception 'SIN_SESION'; end if;
  return v;
end $$;

create or replace function privado.ajustes()
returns public.ajustes language sql stable set search_path = '' as $$
  select * from public.ajustes where id;
$$;

create or replace function privado.seg(s int)
returns interval language sql immutable set search_path = '' as $$
  select make_interval(secs => s);
$$;

create or replace function privado.hoy()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'Europe/Madrid')::date;
$$;

create or replace function privado.hhmm(t timestamptz)
returns text language sql stable set search_path = '' as $$
  select to_char(t at time zone 'Europe/Madrid', 'HH24:MI');
$$;

create or replace function privado.fecha_hora(t timestamptz)
returns text language sql stable set search_path = '' as $$
  select to_char(t at time zone 'Europe/Madrid', 'DD/MM HH24:MI');
$$;

create or replace function privado.es_personal(p_uid uuid)
returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from public.perfiles where id = p_uid and rol = 'personal');
$$;

create or replace function privado.requerir_personal()
returns uuid language plpgsql stable set search_path = '' as $$
declare v uuid := privado.uid();
begin
  if not privado.es_personal(v) then raise exception 'SOLO_PERSONAL'; end if;
  return v;
end $$;

create or replace function privado.etiqueta_incidencia(t text)
returns text language sql immutable set search_path = '' as $$
  select case t when 'enchufe' then 'Enchufe' when 'silla' then 'Silla' when 'mesa' then 'Mesa'
                when 'luz' then 'Luz' when 'limpieza' then 'Limpieza' when 'material' then 'Daño del material'
                else 'Otro' end;
$$;

create or replace function privado.avisar(p_uid uuid, p_titulo text, p_cuerpo text, p_importante boolean default false)
returns void language sql set search_path = '' as $$
  insert into public.avisos (usuario_id, titulo, cuerpo, importante)
  select p_uid, p_titulo, p_cuerpo, p_importante where p_uid is not null;
$$;

create or replace function privado.avisar_personal(p_titulo text, p_cuerpo text)
returns void language sql set search_path = '' as $$
  insert into public.avisos (usuario_id, titulo, cuerpo)
  select id, p_titulo, p_cuerpo from public.perfiles where rol = 'personal';
$$;

-- Auditoría con identificador seudonimizado.
create or replace function privado.evento(p_tipo text, p_recurso uuid default null, p_uid uuid default null)
returns void language sql set search_path = '' as $$
  insert into public.eventos (tipo, usuario_seudonimo, recurso_id)
  values (p_tipo, case when p_uid is null then null else left(md5(p_uid::text), 12) end, p_recurso);
$$;

-- Recalcula el estado visible del recurso (lo que pinta el mapa).
create or replace function privado.refrescar_recurso(p_id uuid)
returns void language plpgsql set search_path = '' as $$
declare
  rec public.recursos;
  v_estado text := 'libre';
  v_mat text := 'disponible';
  v_inc int;
  v_res text;
  t timestamptz := now();
begin
  select * into rec from public.recursos where id = p_id;
  if not found then return; end if;

  if rec.bloqueo is not null and rec.bloqueo @> t then
    v_estado := 'bloqueado';
  else
    select estado into v_res from public.reservas
     where recurso_id = p_id and estado in ('reservado', 'ocupado', 'pausado') and periodo @> t
     limit 1;
    if found then v_estado := v_res; end if;
  end if;

  if rec.tipo = 'material' then
    if rec.en_mantenimiento then
      v_mat := 'mantenimiento';
    elsif exists (select 1 from public.prestamos where recurso_id = p_id and estado = 'activo' and plazo < t) then
      v_mat := 'retrasado';
    elsif exists (select 1 from public.prestamos where recurso_id = p_id and estado in ('activo', 'pendienteRevision')) then
      v_mat := 'prestado';
    elsif exists (select 1 from public.prestamos where recurso_id = p_id and estado = 'reservado' and recoger_antes > t) then
      v_mat := 'reservado';
    end if;
  end if;

  select count(*) into v_inc from public.incidencias where recurso_id = p_id and estado = 'abierta';

  update public.recursos
     set estado = v_estado, estado_material = v_mat, incidencias_abiertas = v_inc, actualizado = now()
   where id = p_id
     and (estado, estado_material, incidencias_abiertas) is distinct from (v_estado, v_mat, v_inc);
end $$;

-- CU-31: avisa al primero de la lista de espera cuando queda un hueco.
create or replace function privado.avisar_hueco(p_recurso uuid)
returns void language plpgsql set search_path = '' as $$
declare
  rec public.recursos;
  a public.alertas;
begin
  select * into rec from public.recursos where id = p_recurso;
  if not found or rec.tipo <> 'puesto' or rec.estado <> 'libre' then return; end if;
  select * into a from public.alertas
   where activa and zona = rec.zona and hasta > now() and rec.caracteristicas @> filtros
   order by creada
   limit 1
   for update skip locked;
  if not found then return; end if;
  update public.alertas set activa = false where id = a.id;
  perform privado.avisar(a.usuario_id, 'Hay un puesto libre',
    format('El puesto %s de la zona %s acaba de quedar libre. ¡Resérvalo!', rec.codigo, rec.zona), true);
end $$;

-- RF-18: cada no-show suma un strike; 3 en 14 días bloquean las reservas 48 h.
create or replace function privado.sumar_strike(p_uid uuid, p_motivo text, p_codigo text)
returns void language plpgsql set search_path = '' as $$
declare
  aj public.ajustes := privado.ajustes();
  n int;
  v_hasta timestamptz;
  p public.perfiles;
begin
  if p_uid is null then return; end if;
  insert into public.strikes (usuario_id, motivo, recurso_codigo) values (p_uid, p_motivo, coalesce(p_codigo, ''));
  if p_motivo <> 'noShow' then return; end if;
  select count(*) into n from public.strikes
   where usuario_id = p_uid and motivo = 'noShow' and fecha > now() - privado.seg(aj.ventana_noshows_s);
  select * into p from public.perfiles where id = p_uid;
  if n >= aj.no_shows_bloqueo and (p.bloqueado_hasta is null or p.bloqueado_hasta <= now()) then
    v_hasta := now() + privado.seg(aj.bloqueo_s);
    update public.perfiles set bloqueado_hasta = v_hasta where id = p_uid;
    perform privado.avisar(p_uid, 'Reservas bloqueadas',
      format('Has acumulado %s no-shows en 14 días. No podrás reservar hasta el %s.', n, privado.fecha_hora(v_hasta)), true);
    perform privado.evento('penalizacion', null, p_uid);
  end if;
end $$;

-- Cierra una reserva y aplica sus efectos (horas de estudio, alertas de hueco).
create or replace function privado.cerrar_reserva(p_id uuid, p_motivo text)
returns void language plpgsql set search_path = '' as $$
declare
  r public.reservas;
  v_estado text;
  v_fin timestamptz;
  v_min int;
begin
  select * into r from public.reservas where id = p_id for update;
  if not found or r.estado not in ('reservado', 'ocupado', 'pausado') then return; end if;
  v_estado := case
    when p_motivo in ('usuario', 'bloqueo') and r.check_in is null then 'cancelada'
    when p_motivo = 'finTiempo' then 'finalizada'
    else 'liberada' end;
  v_fin := least(now(), r.fin);
  update public.reservas
     set estado = v_estado, motivo = p_motivo, fin_real = v_fin, pausa_hasta = null
   where id = p_id;

  if r.tipo = 'puesto' and r.check_in is not null and r.usuario_id is not null then
    v_min := floor(extract(epoch from (v_fin - r.check_in)) / 60);
    if v_min > 0 then
      insert into public.sesiones_estudio (usuario_id, inicio, minutos) values (r.usuario_id, r.check_in, v_min);
    end if;
  end if;

  perform privado.evento('reserva_' || p_motivo, r.recurso_id, r.usuario_id);
  perform privado.refrescar_recurso(r.recurso_id);
  if r.tipo = 'puesto' then perform privado.avisar_hueco(r.recurso_id); end if;
end $$;

-- Antifraude nivel 2: la petición debe salir de la red de la universidad.
create or replace function privado.comprobar_red()
returns void language plpgsql stable set search_path = '' as $$
declare
  aj public.ajustes := privado.ajustes();
  cab text;
  ip inet;
begin
  if aj.simular_fuera_red then raise exception 'FUERA_RED'; end if;
  if not aj.comprobar_red then return; end if;
  cab := trim(split_part(coalesce(current_setting('request.headers', true)::json ->> 'x-forwarded-for', ''), ',', 1));
  begin
    ip := cab::inet;
  exception when others then
    raise exception 'FUERA_RED';
  end;
  if not exists (select 1 from unnest(aj.redes_universidad) red where ip <<= red) then
    raise exception 'FUERA_RED';
  end if;
end $$;

-- Valida la franja (hoy o mañana, de 15 min a la duración máxima).
create or replace function privado.inicio_valido(p_inicio timestamptz, p_minutos int)
returns timestamptz language plpgsql stable set search_path = '' as $$
declare
  aj public.ajustes := privado.ajustes();
  ini timestamptz := greatest(coalesce(p_inicio, now()), now());
begin
  if p_minutos is null or p_minutos < 15 or p_minutos * 60 > aj.max_duracion_s
     or p_inicio < now() - interval '5 minutes'
     or (ini at time zone 'Europe/Madrid')::date > privado.hoy() + 1 then
    raise exception 'DURACION';
  end if;
  return ini;
end $$;

create or replace function privado.pausas_hoy_de(p_uid uuid)
returns int language sql stable set search_path = '' as $$
  select coalesce(sum(pausas_usadas), 0)::int from public.reservas
   where usuario_id = p_uid and (inicio at time zone 'Europe/Madrid')::date = privado.hoy();
$$;

create or replace function privado.tiene_retrasos(p_uid uuid)
returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from public.prestamos where usuario_id = p_uid and estado = 'activo' and plazo < now());
$$;

create or replace function privado.validar_correos(p_correos text[], p_excluir text)
returns text[] language plpgsql stable set search_path = '' as $$
declare
  c text;
  v text[];
begin
  select coalesce(array_agg(distinct lower(trim(e))), '{}') into v
    from unnest(coalesce(p_correos, '{}')) e
   where trim(e) <> '' and lower(trim(e)) <> lower(p_excluir);
  foreach c in array v loop
    if c !~* '@uco\.es$' then
      raise exception 'CORREO_NO_INSTITUCIONAL' using detail = c || ' no es un correo institucional.';
    end if;
    if not exists (select 1 from public.perfiles where email = c) then
      raise exception 'USUARIO_NO_ENCONTRADO' using detail = 'No hay ninguna cuenta con el correo ' || c || '.';
    end if;
  end loop;
  return v;
end $$;

create or replace function privado.crear_incidencia_material(p_recurso uuid, p_descripcion text, p_foto text, p_uid uuid)
returns void language plpgsql set search_path = '' as $$
declare v_id uuid;
begin
  insert into public.incidencias (recurso_id, tipo, descripcion, foto_path, utilizable)
  values (p_recurso, 'material', coalesce(nullif(trim(p_descripcion), ''), 'Avería sin describir.'), p_foto, false)
  on conflict (recurso_id, tipo) where estado = 'abierta' do nothing
  returning id into v_id;
  if v_id is not null and p_uid is not null then
    insert into public.incidencia_reportes (incidencia_id, usuario_id) values (v_id, p_uid) on conflict do nothing;
  end if;
  update public.recursos set en_mantenimiento = true where id = p_recurso;
  perform privado.evento('incidencia_material', p_recurso, p_uid);
  perform privado.refrescar_recurso(p_recurso);
end $$;
