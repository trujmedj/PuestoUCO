-- PuestoUCO · 10. Horario de la biblioteca, etiquetas desde la app y objetos sin etiqueta
--  - Las reservas y las ampliaciones no pueden pasar de la hora de cierre,
--    que configura el personal desde su cuenta (set_horario).
--  - El personal graba o sustituye la etiqueta de un puesto, sala o material
--    (vincular_etiqueta): el token anterior deja de funcionar.
--  - Un objeto personal se puede registrar sin etiqueta.

alter table public.ajustes
  add column hora_apertura time not null default '08:30',
  add column hora_cierre   time not null default '21:30',
  add constraint horario_valido check (hora_apertura < hora_cierre);

create or replace function privado.apertura_de(p timestamptz)
returns timestamptz language sql stable set search_path = '' as $$
  select ((p at time zone 'Europe/Madrid')::date + a.hora_apertura) at time zone 'Europe/Madrid'
    from public.ajustes a where a.id;
$$;  


create or replace function privado.cierre_de(p timestamptz)
returns timestamptz language sql stable set search_path = '' as $$
  select ((p at time zone 'Europe/Madrid')::date + a.hora_cierre) at time zone 'Europe/Madrid'
    from public.ajustes a where a.id;
$$;

-- La franja [p_ini, p_fin) tiene que caer dentro del horario de ese día.
create or replace function privado.comprobar_horario(p_ini timestamptz, p_fin timestamptz)
returns void language plpgsql stable set search_path = '' as $$
declare
  v_abre timestamptz := privado.apertura_de(p_ini);
  v_cierra timestamptz := privado.cierre_de(p_ini);
begin
  if p_ini >= v_cierra then
    raise exception 'FUERA_HORARIO' using detail = format('La biblioteca cierra a las %s.', privado.hhmm(v_cierra));
  end if;
  if p_ini < v_abre - interval '1 minute' then
    raise exception 'FUERA_HORARIO' using detail = format('La biblioteca abre a las %s.', privado.hhmm(v_abre));
  end if;
  if p_fin > v_cierra then
    raise exception 'FUERA_HORARIO'
      using detail = format('La biblioteca cierra a las %s. Elige una duración más corta.', privado.hhmm(v_cierra));
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Reservas: se añade la comprobación del horario.
-- ---------------------------------------------------------------------------
create or replace function public.reservar_puesto(p_recurso uuid, p_inicio timestamptz, p_minutos int)
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  rec public.recursos;
  ini timestamptz;
  per tstzrange;
  r public.reservas;
begin
  select * into rec from public.recursos where id = p_recurso and activo;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;
  if rec.tipo <> 'puesto' then raise exception 'TRANSICION'; end if;
  if exists (select 1 from public.perfiles where id = v_uid and bloqueado_hasta > now()) then
    raise exception 'PENALIZADO';
  end if;
  if exists (select 1 from public.reservas where usuario_id = v_uid and tipo = 'puesto'
               and estado in ('reservado', 'ocupado', 'pausado')) then
    raise exception 'LIMITE_RESERVAS';
  end if;
  ini := privado.inicio_valido(p_inicio, p_minutos);
  per := tstzrange(ini, ini + make_interval(mins => p_minutos));
  perform privado.comprobar_horario(lower(per), upper(per));
  if rec.bloqueo is not null and rec.bloqueo && per then raise exception 'BLOQUEADO'; end if;
  begin
    insert into public.reservas (usuario_id, recurso_id, tipo, periodo)
    values (v_uid, p_recurso, 'puesto', per)
    returning * into r;
  exception
    when exclusion_violation then raise exception 'YA_RESERVADO';
    when unique_violation then raise exception 'LIMITE_RESERVAS';
  end;
  perform privado.evento('reserva_creada', p_recurso, v_uid);
  perform privado.refrescar_recurso(p_recurso);
  return r;
end $$;

create or replace function public.reservar_sala(
  p_sala uuid, p_inicio timestamptz, p_minutos int, p_invitados text[] default '{}')
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  aj public.ajustes := privado.ajustes();
  yo public.perfiles;
  rec public.recursos;
  ini timestamptz;
  per tstzrange;
  v_correos text[];
  r public.reservas;
  inv public.perfiles;
begin
  select * into rec from public.recursos where id = p_sala and activo;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;
  if rec.tipo <> 'sala' then raise exception 'TRANSICION'; end if;
  select * into yo from public.perfiles where id = v_uid;
  if yo.bloqueado_hasta > now() then raise exception 'PENALIZADO'; end if;
  ini := privado.inicio_valido(p_inicio, p_minutos);
  v_correos := privado.validar_correos(p_invitados, yo.email);
  if cardinality(v_correos) + 1 > rec.capacidad then raise exception 'AFORO'; end if;
  per := tstzrange(ini, ini + make_interval(mins => p_minutos));
  perform privado.comprobar_horario(lower(per), upper(per));
  if rec.bloqueo is not null and rec.bloqueo && per then raise exception 'BLOQUEADO'; end if;
  begin
    insert into public.reservas (usuario_id, recurso_id, tipo, periodo, quorum)
    values (v_uid, p_sala, 'sala', per, least(aj.quorum_sala, rec.capacidad))
    returning * into r;
  exception when exclusion_violation then
    raise exception 'YA_RESERVADO';
  end;
  insert into public.miembros_grupo (reserva_id, usuario_id, nombre, email, estado, organizador)
  values (r.id, v_uid, yo.nombre, yo.email, 'aceptado', true);
  for inv in select * from public.perfiles where email = any (v_correos) loop
    insert into public.miembros_grupo (reserva_id, usuario_id, nombre, email)
    values (r.id, inv.id, inv.nombre, inv.email);
    perform privado.avisar(inv.id, 'Invitación a ' || rec.nombre,
      format('%s te invita de %s a %s (%s).', yo.nombre, privado.hhmm(r.inicio), privado.hhmm(r.fin),
             to_char(r.inicio at time zone 'Europe/Madrid', 'DD/MM')));
  end loop;
  perform privado.evento('reserva_sala', p_sala, v_uid);
  perform privado.refrescar_recurso(p_sala);
  return r;
end $$;

-- CU-18: la ampliación no puede pasar de la hora de cierre de la biblioteca.
create or replace function public.ampliar_reserva(p_reserva uuid, p_minutos int)
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  r public.reservas;
  rec public.recursos;
  tramo tstzrange;
  v_cierra timestamptz;
begin
  if p_minutos is null or p_minutos <= 0 or p_minutos > 240 then raise exception 'DURACION'; end if;
  select * into r from public.reservas where id = p_reserva for update;
  if not found or r.estado not in ('reservado', 'ocupado', 'pausado') then raise exception 'TRANSICION'; end if;
  if r.usuario_id is distinct from v_uid then raise exception 'NO_ES_TUYA'; end if;
  if r.tipo = 'puesto' and r.estado = 'reservado' then
    raise exception 'TRANSICION' using detail = 'Haz check-in antes de ampliar la reserva.';
  end if;
  tramo := tstzrange(r.fin, r.fin + make_interval(mins => p_minutos));
  v_cierra := privado.cierre_de(r.inicio);
  if upper(tramo) > v_cierra then
    raise exception 'CIERRE'
      using detail = format('No se puede ampliar más allá del cierre de la biblioteca (%s).', privado.hhmm(v_cierra));
  end if;
  select * into rec from public.recursos where id = r.recurso_id;
  if rec.bloqueo is not null and rec.bloqueo && tramo then raise exception 'SIGUIENTE_RESERVADA'; end if;
  begin
    update public.reservas set periodo = tstzrange(r.inicio, upper(tramo)) where id = r.id returning * into r;
  exception when exclusion_violation then
    raise exception 'SIGUIENTE_RESERVADA';
  end;
  perform privado.evento('ampliar', r.recurso_id, v_uid);
  return r;
end $$;

-- El personal configura el horario desde Gestión.
create or replace function public.set_horario(p_apertura time, p_cierre time)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := privado.requerir_personal();
begin
  if p_apertura is null or p_cierre is null or p_apertura >= p_cierre then
    raise exception 'HORARIO' using detail = 'La hora de apertura tiene que ser anterior a la de cierre.';
  end if;
  update public.ajustes set hora_apertura = p_apertura, hora_cierre = p_cierre where id;
  perform privado.evento('horario', null, v_uid);
end $$;

-- ---------------------------------------------------------------------------
-- Etiquetas: grabar o sustituir la de un puesto, sala o material.
-- ---------------------------------------------------------------------------
create or replace function public.vincular_etiqueta(p_recurso uuid, p_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := privado.requerir_personal();
begin
  if not exists (select 1 from public.recursos where id = p_recurso and activo) then
    raise exception 'ETIQUETA_DESCONOCIDA';
  end if;
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{6,64}$' then
    raise exception 'TOKEN' using detail = 'El identificador de la etiqueta no es válido.';
  end if;
  if exists (select 1 from public.etiquetas where token = p_token) then raise exception 'ETIQUETA_EN_USO'; end if;
  delete from public.etiquetas where recurso_id = p_recurso;
  insert into public.etiquetas (token, recurso_id) values (p_token, p_recurso);
  perform privado.evento('etiqueta_vinculada', p_recurso, v_uid);
end $$;

-- ---------------------------------------------------------------------------
-- Objetos: la etiqueta pasa a ser opcional.
-- ---------------------------------------------------------------------------
drop function if exists public.registrar_objeto(text, text, text, text);
create or replace function public.registrar_objeto(
  p_nombre text, p_categoria text, p_token text default null, p_descripcion text default '')
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  v_id uuid;
  v_token text := nullif(trim(coalesce(p_token, '')), '');
begin
  if trim(coalesce(p_nombre, '')) = '' then raise exception 'NOMBRE'; end if;
  if v_token is not null and exists (select 1 from public.etiquetas where token = v_token) then
    raise exception 'ETIQUETA_EN_USO';
  end if;
  insert into public.objetos (dueno_id, nombre, categoria, descripcion)
  values (v_uid, trim(p_nombre), coalesce(p_categoria, 'otro'), left(trim(coalesce(p_descripcion, '')), 300))
  returning id into v_id;
  if v_token is not null then
    insert into public.etiquetas (token, objeto_id) values (v_token, v_id);
  end if;
  perform privado.evento('objeto_registrado', null, v_uid);
  return v_id;
end $$;

revoke execute on function public.set_horario(time, time) from public, anon;
revoke execute on function public.vincular_etiqueta(uuid, text) from public, anon;
revoke execute on function public.registrar_objeto(text, text, text, text) from public, anon;
grant execute on function public.set_horario(time, time) to authenticated;
grant execute on function public.vincular_etiqueta(uuid, text) to authenticated;
grant execute on function public.registrar_objeto(text, text, text, text) to authenticated;
grant execute on function public.reservar_puesto(uuid, timestamptz, int) to authenticated;
grant execute on function public.reservar_sala(uuid, timestamptz, int, text[]) to authenticated;
grant execute on function public.ampliar_reserva(uuid, int) to authenticated;
