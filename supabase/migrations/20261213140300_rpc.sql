-- PuestoUCO · 4. Funciones RPC (las que llama la app con supabase.rpc)
-- Cada una comprueba las reglas y escribe en una única transacción.
-- Errores: raise exception '<CODIGO>' (ver lib/core/errores.dart).

-- ============================================================================
-- Puestos (CU-05 a CU-09, CU-18)
-- ============================================================================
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
  ini := privado.inicio_valido(p_inicio, p_minutos);
  per := tstzrange(ini, ini + make_interval(mins => p_minutos));
  if rec.bloqueo is not null and rec.bloqueo && per then raise exception 'BLOQUEADO'; end if;
  begin
    insert into public.reservas (usuario_id, recurso_id, tipo, periodo)
    values (v_uid, p_recurso, 'puesto', per)
    returning * into r;
  exception
    when exclusion_violation then raise exception 'YA_RESERVADO';     -- sin_solapes
    when unique_violation then raise exception 'LIMITE_RESERVAS';     -- una_reserva_activa
  end;
  perform privado.evento('reserva_creada', p_recurso, v_uid);
  perform privado.refrescar_recurso(p_recurso);
  return r;
end $$;

create or replace function public.hacer_check_in(p_reserva uuid)
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  aj public.ajustes := privado.ajustes();
  r public.reservas;
begin
  select * into r from public.reservas where id = p_reserva for update;
  if not found then raise exception 'TRANSICION'; end if;
  if r.usuario_id is distinct from v_uid then raise exception 'NO_ES_TUYA'; end if;
  if r.estado <> 'reservado' then raise exception 'TRANSICION'; end if;
  if now() < r.inicio then
    raise exception 'AUN_NO' using detail = 'Tu reserva empieza a las ' || privado.hhmm(r.inicio) || '.';
  end if;
  -- RNF-05: el reloj es el del servidor, aunque pg_cron aún no haya pasado.
  if now() > r.inicio + privado.seg(aj.ventana_checkin_s) then raise exception 'VENTANA_VENCIDA'; end if;
  perform privado.comprobar_red();
  update public.reservas set estado = 'ocupado', check_in = now() where id = r.id returning * into r;
  perform privado.evento('check_in', r.recurso_id, v_uid);
  perform privado.refrescar_recurso(r.recurso_id);
  return r;
end $$;

create or replace function public.pausar(p_reserva uuid)
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  aj public.ajustes := privado.ajustes();
  r public.reservas;
begin
  select * into r from public.reservas where id = p_reserva for update;
  if not found then raise exception 'TRANSICION'; end if;
  if r.usuario_id is distinct from v_uid then raise exception 'NO_ES_TUYA'; end if;
  if r.estado <> 'ocupado' then raise exception 'TRANSICION'; end if;
  if privado.pausas_hoy_de(v_uid) >= aj.max_pausas_dia then raise exception 'SIN_PAUSAS'; end if;
  update public.reservas
     set estado = 'pausado',
         pausa_hasta = least(now() + privado.seg(aj.duracion_pausa_s), r.fin),
         pausas_usadas = pausas_usadas + 1,
         pausa_pomodoro = false
   where id = r.id
  returning * into r;
  perform privado.evento('pausa', r.recurso_id, v_uid);
  perform privado.refrescar_recurso(r.recurso_id);
  return r;
end $$;

create or replace function public.reanudar(p_reserva uuid)
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  r public.reservas;
begin
  select * into r from public.reservas where id = p_reserva for update;
  if not found then raise exception 'TRANSICION'; end if;
  if r.usuario_id is distinct from v_uid then raise exception 'NO_ES_TUYA'; end if;
  if r.estado <> 'pausado' then raise exception 'TRANSICION'; end if;
  if r.pausa_hasta is not null and r.pausa_hasta <= now() then raise exception 'PAUSA_VENCIDA'; end if;
  update public.reservas set estado = 'ocupado', pausa_hasta = null, pausa_pomodoro = false
   where id = r.id returning * into r;
  perform privado.evento('reanudar', r.recurso_id, v_uid);
  perform privado.refrescar_recurso(r.recurso_id);
  return r;
end $$;

create or replace function public.liberar(p_reserva uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  r public.reservas;
  m record;
  v_sala text;
begin
  select * into r from public.reservas where id = p_reserva for update;
  if not found or r.estado not in ('reservado', 'ocupado', 'pausado') then raise exception 'TRANSICION'; end if;
  if r.usuario_id is distinct from v_uid then raise exception 'NO_ES_TUYA'; end if;
  perform privado.cerrar_reserva(r.id, 'usuario');
  if r.tipo = 'sala' then
    select nombre into v_sala from public.recursos where id = r.recurso_id;
    for m in select usuario_id from public.miembros_grupo where reserva_id = r.id and usuario_id <> v_uid loop
      perform privado.avisar(m.usuario_id, 'Reserva de sala cancelada',
        format('El organizador ha cancelado la reserva de %s.', v_sala));
    end loop;
  end if;
end $$;

create or replace function public.ampliar_reserva(p_reserva uuid, p_minutos int)
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  r public.reservas;
  rec public.recursos;
  tramo tstzrange;
begin
  if p_minutos is null or p_minutos <= 0 or p_minutos > 240 then raise exception 'DURACION'; end if;
  select * into r from public.reservas where id = p_reserva for update;
  if not found or r.estado not in ('reservado', 'ocupado', 'pausado') then raise exception 'TRANSICION'; end if;
  if r.usuario_id is distinct from v_uid then raise exception 'NO_ES_TUYA'; end if;
  if r.tipo = 'puesto' and r.estado = 'reservado' then
    raise exception 'TRANSICION' using detail = 'Haz check-in antes de ampliar la reserva.';
  end if;
  tramo := tstzrange(r.fin, r.fin + make_interval(mins => p_minutos));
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

create or replace function public.pausas_hoy()
returns int language sql stable security definer set search_path = '' as $$
  select privado.pausas_hoy_de(privado.uid());
$$;

-- Periodos ya reservados (sin datos de quién) en las próximas 48 h.
create or replace function public.periodos_ocupados(p_tipo text, p_recurso uuid default null)
returns table (recurso_id uuid, inicio timestamptz, fin timestamptz)
language sql stable security definer set search_path = '' as $$
  select r.recurso_id, r.inicio, r.fin
    from public.reservas r
   where r.tipo = p_tipo
     and (p_recurso is null or r.recurso_id = p_recurso)
     and r.estado in ('reservado', 'ocupado', 'pausado')
     and r.fin > now() and r.inicio < now() + interval '48 hours'
  union all
  select rc.id, rc.bloqueo_inicio, rc.bloqueo_fin
    from public.recursos rc
   where rc.tipo = p_tipo
     and (p_recurso is null or rc.id = p_recurso)
     and rc.bloqueo is not null and rc.bloqueo_fin > now()
   order by 2;
$$;

-- ============================================================================
-- Incidencias (CU-33, RF-16, RF-19)
-- ============================================================================
create or replace function public.reportar_incidencia(
  p_recurso uuid, p_tipo text, p_utilizable boolean, p_descripcion text default '', p_foto text default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  rec public.recursos;
  i public.incidencias;
  v_nueva boolean := false;
begin
  select * into rec from public.recursos where id = p_recurso and activo;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;
  if p_tipo not in ('enchufe', 'silla', 'mesa', 'luz', 'limpieza', 'otro') then raise exception 'TRANSICION'; end if;

  select * into i from public.incidencias
   where recurso_id = p_recurso and tipo = p_tipo and estado = 'abierta' for update;
  if not found then
    begin
      insert into public.incidencias (recurso_id, tipo, descripcion, foto_path, utilizable)
      values (p_recurso, p_tipo, left(coalesce(trim(p_descripcion), ''), 500), p_foto, p_utilizable)
      returning * into i;
      v_nueva := true;
    exception when unique_violation then
      -- Otra persona la ha creado a la vez: se suma como confirmación.
      select * into i from public.incidencias
       where recurso_id = p_recurso and tipo = p_tipo and estado = 'abierta' for update;
    end;
  end if;

  insert into public.incidencia_reportes (incidencia_id, usuario_id) values (i.id, v_uid) on conflict do nothing;

  if v_nueva then
    perform privado.avisar_personal('Nueva incidencia: ' || rec.codigo,
      privado.etiqueta_incidencia(p_tipo) ||
      case when p_utilizable then '' else ' · no se puede usar. ¿Bloquear el puesto?' end);
    perform privado.evento('incidencia_nueva', p_recurso, v_uid);
    perform privado.refrescar_recurso(p_recurso);
    return jsonb_build_object('nueva', true, 'confirmaciones', 1);
  end if;

  if found then
    update public.incidencias
       set confirmaciones = confirmaciones + 1, utilizable = utilizable and p_utilizable
     where id = i.id returning * into i;
    perform privado.evento('incidencia_confirmada', p_recurso, v_uid);
  end if;
  return jsonb_build_object('nueva', false, 'confirmaciones', i.confirmaciones);
end $$;

create or replace function public.resolver_incidencia(p_incidencia uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.requerir_personal();
  i public.incidencias;
  rec public.recursos;
  m record;
begin
  update public.incidencias set estado = 'resuelta', cierre = now()
   where id = p_incidencia and estado = 'abierta' returning * into i;
  if not found then return; end if;
  select * into rec from public.recursos where id = i.recurso_id;
  if rec.tipo = 'material'
     and not exists (select 1 from public.incidencias where recurso_id = rec.id and estado = 'abierta') then
    update public.recursos set en_mantenimiento = false where id = rec.id;
  end if;
  for m in select usuario_id from public.incidencia_reportes where incidencia_id = i.id loop
    perform privado.avisar(m.usuario_id, 'Incidencia resuelta',
      format('%s en %s: resuelta. ¡Gracias por avisar!', privado.etiqueta_incidencia(i.tipo), rec.codigo));
  end loop;
  perform privado.evento('incidencia_resuelta', i.recurso_id, v_uid);
  perform privado.refrescar_recurso(i.recurso_id);
end $$;

-- ============================================================================
-- Salas de grupo (CU-14 a CU-17)
-- ============================================================================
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

create or replace function public.invitar(p_reserva uuid, p_emails text[])
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  yo public.perfiles;
  r public.reservas;
  rec public.recursos;
  v_correos text[];
  v_actuales int;
  inv public.perfiles;
begin
  select * into r from public.reservas where id = p_reserva for update;
  if not found or r.estado not in ('reservado', 'ocupado', 'pausado') then raise exception 'TRANSICION'; end if;
  if not exists (select 1 from public.miembros_grupo where reserva_id = r.id and usuario_id = v_uid and organizador) then
    raise exception 'NO_ES_TUYA';
  end if;
  select * into yo from public.perfiles where id = v_uid;
  select * into rec from public.recursos where id = r.recurso_id;
  select coalesce(array_agg(c), '{}') into v_correos
    from unnest(privado.validar_correos(p_emails, yo.email)) c
   where not exists (select 1 from public.miembros_grupo m where m.reserva_id = r.id and m.email = c);
  select count(*) into v_actuales from public.miembros_grupo where reserva_id = r.id;
  if v_actuales + cardinality(v_correos) > rec.capacidad then raise exception 'AFORO'; end if;
  for inv in select * from public.perfiles where email = any (v_correos) loop
    insert into public.miembros_grupo (reserva_id, usuario_id, nombre, email) values (r.id, inv.id, inv.nombre, inv.email);
    perform privado.avisar(inv.id, 'Invitación a ' || rec.nombre,
      format('%s te invita de %s a %s.', yo.nombre, privado.hhmm(r.inicio), privado.hhmm(r.fin)));
  end loop;
end $$;

create or replace function public.responder_invitacion(p_reserva uuid, p_aceptar boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := privado.uid();
begin
  if not exists (select 1 from public.miembros_grupo where reserva_id = p_reserva and usuario_id = v_uid) then
    raise exception 'NO_MIEMBRO';
  end if;
  if p_aceptar then
    update public.miembros_grupo set estado = 'aceptado'
     where reserva_id = p_reserva and usuario_id = v_uid and estado = 'pendiente';
  else
    delete from public.miembros_grupo where reserva_id = p_reserva and usuario_id = v_uid and not organizador;
  end if;
end $$;

-- CU-16: llegada de un miembro; con quórum la sala pasa a Ocupada.
create or replace function public.confirmar_llegada(p_reserva uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  r public.reservas;
  n int;
  m record;
begin
  select * into r from public.reservas where id = p_reserva for update;
  if not found or r.estado not in ('reservado', 'ocupado', 'pausado') then raise exception 'TRANSICION'; end if;
  if not exists (select 1 from public.miembros_grupo where reserva_id = r.id and usuario_id = v_uid) then
    raise exception 'NO_MIEMBRO';
  end if;
  if now() < r.inicio - interval '10 minutes' then
    raise exception 'AUN_NO' using detail = 'La reserva empieza a las ' || privado.hhmm(r.inicio) || '.';
  end if;
  perform privado.comprobar_red();
  update public.miembros_grupo set estado = 'llegado', llegada = coalesce(llegada, now())
   where reserva_id = r.id and usuario_id = v_uid;
  select count(*) into n from public.miembros_grupo where reserva_id = r.id and estado = 'llegado';
  if r.estado = 'reservado' and n >= r.quorum then
    update public.reservas set estado = 'ocupado', check_in = now() where id = r.id;
    for m in select usuario_id from public.miembros_grupo where reserva_id = r.id and usuario_id <> v_uid loop
      perform privado.avisar(m.usuario_id, 'Quórum alcanzado', 'La sala ya está confirmada para vuestro grupo.');
    end loop;
  end if;
  perform privado.evento('llegada_sala', r.recurso_id, v_uid);
  perform privado.refrescar_recurso(r.recurso_id);
end $$;

-- ============================================================================
-- Préstamo de material (CU-20 a CU-24)
-- ============================================================================
create or replace function public.reservar_material(p_recurso uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  aj public.ajustes := privado.ajustes();
  rec public.recursos;
begin
  select * into rec from public.recursos where id = p_recurso and activo and tipo = 'material' for update;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;
  if privado.tiene_retrasos(v_uid) then raise exception 'PRESTAMO_RETRASADO'; end if;
  perform privado.refrescar_recurso(p_recurso);
  if (select estado_material from public.recursos where id = p_recurso) <> 'disponible' then
    raise exception 'NO_DISPONIBLE';
  end if;
  insert into public.prestamos (recurso_id, usuario_id, estado, recoger_antes)
  values (p_recurso, v_uid, 'reservado', now() + privado.seg(aj.reserva_material_s));
  perform privado.evento('material_reservado', p_recurso, v_uid);
  perform privado.refrescar_recurso(p_recurso);
end $$;

create or replace function public.cancelar_reserva_material(p_prestamo uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  p public.prestamos;
begin
  update public.prestamos set estado = 'caducado'
   where id = p_prestamo and usuario_id = v_uid and estado = 'reservado'
  returning * into p;
  if not found then raise exception 'TRANSICION'; end if;
  perform privado.refrescar_recurso(p.recurso_id);
end $$;

create or replace function public.retirar_material(p_recurso uuid)
returns public.prestamos language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  aj public.ajustes := privado.ajustes();
  rec public.recursos;
  mio public.prestamos;
  p public.prestamos;
begin
  select * into rec from public.recursos where id = p_recurso and activo and tipo = 'material' for update;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;
  if privado.tiene_retrasos(v_uid) then raise exception 'PRESTAMO_RETRASADO'; end if;
  perform privado.refrescar_recurso(p_recurso);
  select * into mio from public.prestamos
   where recurso_id = p_recurso and usuario_id = v_uid and estado = 'reservado' and recoger_antes > now()
   limit 1;
  if found then
    update public.prestamos
       set estado = 'activo', inicio = now(), plazo = now() + privado.seg(aj.plazo_prestamo_s)
     where id = mio.id returning * into p;
  elsif (select estado_material from public.recursos where id = p_recurso) = 'disponible' then
    insert into public.prestamos (recurso_id, usuario_id, estado, inicio, plazo)
    values (p_recurso, v_uid, 'activo', now(), now() + privado.seg(aj.plazo_prestamo_s))
    returning * into p;
  else
    raise exception 'NO_DISPONIBLE';
  end if;
  perform privado.evento('material_retirado', p_recurso, v_uid);
  perform privado.refrescar_recurso(p_recurso);
  return p;
end $$;

create or replace function public.devolver_material(p_recurso uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  rec public.recursos;
  p public.prestamos;
begin
  select * into rec from public.recursos where id = p_recurso;
  update public.prestamos
     set estado = 'pendienteRevision', devolucion = now(), con_retraso = (plazo is not null and now() > plazo)
   where recurso_id = p_recurso and usuario_id = v_uid and estado = 'activo'
  returning * into p;
  if not found then raise exception 'TRANSICION'; end if;
  perform privado.avisar_personal('Devolución pendiente',
    format('%s (%s) espera revisión en el mostrador.', rec.nombre, rec.codigo));
  perform privado.evento('material_devuelto', p_recurso, v_uid);
  perform privado.refrescar_recurso(p_recurso);
end $$;

-- CU-22 y Test-11: con daños, mantenimiento sin strike; con retraso, strike.
create or replace function public.confirmar_revision(p_prestamo uuid, p_con_danos boolean default false, p_descripcion text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.requerir_personal();
  p public.prestamos;
  rec public.recursos;
begin
  update public.prestamos set estado = 'cerrado', con_danos = p_con_danos
   where id = p_prestamo and estado = 'pendienteRevision'
  returning * into p;
  if not found then raise exception 'TRANSICION'; end if;
  select * into rec from public.recursos where id = p.recurso_id;
  if p_con_danos then
    perform privado.crear_incidencia_material(rec.id,
      coalesce(nullif(trim(p_descripcion), ''), 'Daños detectados en la devolución.'), null, v_uid);
    perform privado.avisar(p.usuario_id, 'Devolución revisada',
      format('%s se ha devuelto con daños y pasa a mantenimiento.', rec.nombre));
  elsif p.con_retraso then
    perform privado.sumar_strike(p.usuario_id, 'retraso', rec.codigo);
    perform privado.avisar(p.usuario_id, 'Devolución con retraso',
      format('Has devuelto %s fuera de plazo. Se ha sumado un strike.', rec.nombre));
  else
    perform privado.avisar(p.usuario_id, 'Devolución confirmada',
      format('El personal ha revisado %s. ¡Gracias!', rec.nombre));
  end if;
  perform privado.refrescar_recurso(rec.id);
end $$;

create or replace function public.alta_material(p_nombre text, p_categoria text, p_codigo text, p_token text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.requerir_personal();
  v_id uuid;
  v_cod text := upper(trim(p_codigo));
begin
  if exists (select 1 from public.etiquetas where token = p_token) then raise exception 'ETIQUETA_EN_USO'; end if;
  if v_cod = '' or exists (select 1 from public.recursos where codigo = v_cod) then
    raise exception 'CODIGO' using detail = 'El código está vacío o ya existe.';
  end if;
  insert into public.recursos (tipo, codigo, nombre, categoria, planta)
  values ('material', v_cod, trim(p_nombre), p_categoria, 'Mostrador planta baja')
  returning id into v_id;
  insert into public.etiquetas (token, recurso_id) values (p_token, v_id);
  perform privado.evento('material_alta', v_id, v_uid);
  return v_id;
end $$;

create or replace function public.modificar_material(p_recurso uuid, p_nombre text, p_categoria text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform privado.requerir_personal();
  update public.recursos set nombre = trim(p_nombre), categoria = p_categoria, actualizado = now()
   where id = p_recurso and tipo = 'material';
end $$;

create or replace function public.baja_material(p_recurso uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := privado.requerir_personal();
begin
  if exists (select 1 from public.prestamos where recurso_id = p_recurso and estado in ('activo', 'pendienteRevision')) then
    raise exception 'EN_PRESTAMO' using detail = 'No se puede dar de baja: está prestado.';
  end if;
  update public.recursos set activo = false, actualizado = now() where id = p_recurso and tipo = 'material';
  perform privado.evento('material_baja', p_recurso, v_uid);
end $$;

create or replace function public.registrar_incidencia_material(p_recurso uuid, p_descripcion text, p_foto text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := privado.requerir_personal();
begin
  perform privado.crear_incidencia_material(p_recurso, p_descripcion, p_foto, v_uid);
end $$;

-- ============================================================================
-- Objetos personales y perdidos (CU-25 a CU-28)
-- ============================================================================
create or replace function public.registrar_objeto(p_nombre text, p_categoria text, p_token text, p_descripcion text default '')
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  v_id uuid;
begin
  if trim(coalesce(p_nombre, '')) = '' then raise exception 'NOMBRE'; end if;
  if exists (select 1 from public.etiquetas where token = p_token) then raise exception 'ETIQUETA_EN_USO'; end if;
  insert into public.objetos (dueno_id, nombre, categoria, descripcion)
  values (v_uid, trim(p_nombre), coalesce(p_categoria, 'otro'), left(trim(coalesce(p_descripcion, '')), 300))
  returning id into v_id;
  insert into public.etiquetas (token, objeto_id) values (p_token, v_id);
  perform privado.evento('objeto_registrado', null, v_uid);
  return v_id;
end $$;

create or replace function public.marcar_perdido(p_objeto uuid, p_perdido boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  o public.objetos;
  e record;
begin
  update public.objetos set perdido = p_perdido where id = p_objeto and dueno_id = v_uid returning * into o;
  if not found then raise exception 'NO_ES_TUYA'; end if;
  if p_perdido then
    for e in select * from public.encontrados where not entregado and categoria = o.categoria loop
      perform privado.avisar(v_uid, 'Posible coincidencia',
        format('La biblioteca tiene "%s" encontrado en %s. Pásate por el mostrador.', e.descripcion, e.lugar), true);
    end loop;
  end if;
  perform privado.evento(case when p_perdido then 'objeto_perdido' else 'objeto_recuperado' end, null, v_uid);
end $$;

-- Ficha pública mínima: se puede consultar sin sesión (CU-27).
create or replace function public.ficha_publica(p_token text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
           'nombre', o.nombre,
           'categoria', o.categoria,
           'perdido', o.perdido,
           'descripcion', case when o.perdido then o.descripcion else '' end)
    from public.etiquetas et join public.objetos o on o.id = et.objeto_id
   where et.token = p_token;
$$;

-- Aviso al dueño sin revelar el contacto de ninguna de las partes.
create or replace function public.avisar_dueno(p_token text, p_mensaje text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  o public.objetos;
  v_personal boolean := coalesce(privado.es_personal(auth.uid()), false);
  v_texto text := left(coalesce(nullif(trim(p_mensaje), ''), 'Alguien lo ha encontrado.'), 500);
begin
  select ob.* into o from public.etiquetas et join public.objetos ob on ob.id = et.objeto_id where et.token = p_token;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;
  if not o.perdido and not v_personal then raise exception 'NO_PERDIDO'; end if;
  -- Freno contra abusos: como mucho 10 avisos por objeto y hora.
  if (select count(*) from public.eventos
       where tipo = 'aviso_dueno' and usuario_seudonimo = left(md5(o.dueno_id::text), 12)
         and fecha > now() - interval '1 hour') >= 10 then
    raise exception 'DEMASIADOS_AVISOS';
  end if;
  perform privado.avisar(o.dueno_id,
    format('%s ha encontrado tu %s', case when v_personal then 'La biblioteca' else 'Alguien' end, lower(o.nombre)),
    v_texto, true);
  perform privado.evento('aviso_dueno', null, o.dueno_id);
end $$;

create or replace function public.publicar_encontrado(p_categoria text, p_descripcion text, p_lugar text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.requerir_personal();
  e public.encontrados;
  o record;
begin
  insert into public.encontrados (categoria, descripcion, lugar)
  values (p_categoria, trim(p_descripcion), trim(p_lugar)) returning * into e;
  for o in select * from public.objetos where perdido and categoria = p_categoria loop
    perform privado.avisar(o.dueno_id, 'Posible coincidencia',
      format('La biblioteca ha encontrado "%s" en %s. ¿Es tu %s?', e.descripcion, e.lugar, lower(o.nombre)), true);
  end loop;
  perform privado.evento('encontrado_publicado', null, v_uid);
end $$;

create or replace function public.marcar_entregado(p_encontrado uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform privado.requerir_personal();
  update public.encontrados set entregado = true where id = p_encontrado;
end $$;

-- ============================================================================
-- Estudio y recomendaciones (CU-29 a CU-32)
-- ============================================================================
create or replace function public.registrar_sesion(p_minutos int, p_pomodoro boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := privado.uid();
begin
  if p_minutos is null or p_minutos <= 0 then return; end if;
  insert into public.sesiones_estudio (usuario_id, inicio, minutos, pomodoro)
  values (v_uid, now() - make_interval(mins => least(p_minutos, 300)), least(p_minutos, 300), p_pomodoro);
end $$;

create or replace function public.iniciar_descanso_pomodoro(p_reserva uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  aj public.ajustes := privado.ajustes();
  r public.reservas;
begin
  select * into r from public.reservas where id = p_reserva and usuario_id = v_uid for update;
  if not found or r.estado <> 'ocupado' then raise exception 'TRANSICION'; end if;
  update public.reservas
     set estado = 'pausado', pausa_pomodoro = true,
         pausa_hasta = least(now() + privado.seg(aj.pomodoro_descanso_s), r.fin)
   where id = r.id;
  perform privado.refrescar_recurso(r.recurso_id);
end $$;

create or replace function public.terminar_descanso_pomodoro(p_reserva uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  r public.reservas;
begin
  update public.reservas set estado = 'ocupado', pausa_hasta = null, pausa_pomodoro = false
   where id = p_reserva and usuario_id = v_uid and estado = 'pausado' and pausa_pomodoro
  returning * into r;
  if found then perform privado.refrescar_recurso(r.recurso_id); end if;
end $$;

create or replace function public.ranking_semanal()
returns table (nombre text, minutos int, soy_yo boolean)
language sql stable security definer set search_path = '' as $$
  select split_part(p.nombre, ' ', 1) || coalesce(' ' || nullif(left(split_part(p.nombre, ' ', 2), 1), '') || '.', ''),
         sum(s.minutos)::int,
         p.id = auth.uid()
    from public.sesiones_estudio s
    join public.perfiles p on p.id = s.usuario_id
   where p.ranking_visible
     and s.inicio >= (date_trunc('week', now() at time zone 'Europe/Madrid') at time zone 'Europe/Madrid')
   group by p.id, p.nombre
   order by 2 desc
   limit 10;
$$;

-- CU-32: ocupación media por zona y hora en el mismo día de la semana de las
-- últimas 4 semanas. Vacío si hay menos de dos semanas de datos.
create or replace function public.ocupacion_historica()
returns table (zona text, hora int, ocupacion double precision)
language sql stable security definer set search_path = '' as $$
  with suficiente as (
    select min(inicio) < now() - interval '14 days' as ok
      from public.reservas where tipo = 'puesto' and estado not in ('reservado', 'ocupado', 'pausado')
  ),
  zonas as (
    select zona, count(*) as n from public.recursos where tipo = 'puesto' and activo group by zona
  ),
  dias as (
    select privado.hoy() - 7 * s as d from generate_series(1, 4) s
  ),
  dias_con_datos as (
    select z.zona, d.d
      from zonas z cross join dias d
     where exists (select 1 from public.reservas r join public.recursos rc on rc.id = r.recurso_id
                    where rc.zona = z.zona and r.tipo = 'puesto'
                      and (r.inicio at time zone 'Europe/Madrid')::date = d.d)
  ),
  franjas as (
    select dc.zona, z.n, dc.d, h,
           (dc.d + make_interval(hours => h)) at time zone 'Europe/Madrid' as ini,
           (dc.d + make_interval(hours => h + 1)) at time zone 'Europe/Madrid' as fin
      from dias_con_datos dc join zonas z using (zona) cross join generate_series(8, 21) h
  ),
  ocupado as (
    select f.zona, f.h, f.d, f.n,
           coalesce(sum(extract(epoch from (least(coalesce(r.fin_real, r.fin), f.fin) - greatest(r.check_in, f.ini))) / 60)
                    filter (where r.id is not null), 0) as minutos
      from franjas f
      left join public.recursos rc on rc.zona = f.zona and rc.tipo = 'puesto'
      left join public.reservas r
        on r.recurso_id = rc.id and r.check_in is not null
       and r.check_in < f.fin and coalesce(r.fin_real, r.fin) > f.ini
     group by f.zona, f.h, f.d, f.n
  )
  select o.zona, o.h, avg(least(o.minutos / (60.0 * o.n), 1.0))::double precision
    from ocupado o, suficiente s
   where s.ok
   group by o.zona, o.h
   order by o.zona, o.h;
$$;

create or replace function public.suscribir_alerta(p_zona text, p_filtros text[] default '{}')
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  aj public.ajustes := privado.ajustes();
begin
  if exists (select 1 from public.alertas where usuario_id = v_uid and activa and zona = p_zona and hasta > now()) then
    raise exception 'ALERTA_REPETIDA';
  end if;
  insert into public.alertas (usuario_id, zona, filtros, hasta)
  values (v_uid, p_zona, coalesce(p_filtros, '{}'), now() + privado.seg(aj.validez_alerta_s));
  perform privado.evento('alerta_hueco', null, v_uid);
end $$;

create or replace function public.cancelar_alerta(p_alerta uuid)
returns void language sql security definer set search_path = '' as $$
  update public.alertas set activa = false where id = p_alerta and usuario_id = privado.uid();
$$;

-- ============================================================================
-- Gestión del personal (CU-12, CU-13)
-- ============================================================================
create or replace function public.bloquear_puesto(p_recurso uuid, p_motivo text, p_hasta timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.requerir_personal();
  rec public.recursos;
  r public.reservas;
  v_bloqueo tstzrange;
begin
  if p_hasta <= now() then raise exception 'DURACION'; end if;
  v_bloqueo := tstzrange(now(), p_hasta);
  update public.recursos set bloqueo = v_bloqueo, motivo_bloqueo = p_motivo, actualizado = now()
   where id = p_recurso returning * into rec;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;
  -- Se cancelan las reservas afectadas y se avisa a sus usuarios (sin strike).
  for r in select * from public.reservas
            where recurso_id = p_recurso and estado in ('reservado', 'ocupado', 'pausado') and periodo && v_bloqueo
            for update loop
    perform privado.cerrar_reserva(r.id, 'bloqueo');
    perform privado.avisar(r.usuario_id, 'Reserva cancelada',
      format('El personal ha bloqueado %s (%s). Busca otro sitio en el mapa.', rec.nombre, p_motivo), true);
  end loop;
  perform privado.evento('bloqueo', p_recurso, v_uid);
  perform privado.refrescar_recurso(p_recurso);
end $$;

create or replace function public.desbloquear_puesto(p_recurso uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := privado.requerir_personal();
begin
  update public.recursos set bloqueo = null, motivo_bloqueo = null, actualizado = now() where id = p_recurso;
  perform privado.refrescar_recurso(p_recurso);
  perform privado.avisar_hueco(p_recurso);
  perform privado.evento('desbloqueo', p_recurso, v_uid);
end $$;

-- KPI del apartado 1.3.3.
create or replace function public.resumen_ocupacion()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_desde7 timestamptz := (privado.hoy() - 7)::timestamp at time zone 'Europe/Madrid';
  v_desde14 timestamptz := (privado.hoy() - 14)::timestamp at time zone 'Europe/Madrid';
  v_n int;
  v_creadas int;
  v_checkin int;
  v_noshow int;
  v_pausas int;
  v_pausas_vencidas int;
  v_minutos double precision;
  v_zonas jsonb;
  v_franjas jsonb;
begin
  perform privado.requerir_personal();
  select count(*) into v_n from public.recursos where tipo = 'puesto' and activo;

  select count(*), count(check_in), count(*) filter (where motivo = 'noShow'),
         coalesce(sum(pausas_usadas), 0), count(*) filter (where motivo = 'pausaVencida')
    into v_creadas, v_checkin, v_noshow, v_pausas, v_pausas_vencidas
    from public.reservas where tipo = 'puesto' and inicio > v_desde14 and inicio < now();

  select coalesce(sum(extract(epoch from (least(coalesce(fin_real, case when estado in ('ocupado', 'pausado') then now() else fin end), now())
                                           - greatest(check_in, v_desde7))) / 60), 0)
    into v_minutos
    from public.reservas
   where tipo = 'puesto' and check_in is not null and coalesce(fin_real, fin) > v_desde7 and check_in < now();

  select coalesce(jsonb_object_agg(zona, ratio), '{}') into v_zonas from (
    select zona, avg(case when estado in ('reservado', 'ocupado', 'pausado') then 1.0 else 0.0 end) as ratio
      from public.recursos where tipo = 'puesto' and activo group by zona) z;

  select coalesce(jsonb_object_agg(h::text, ratio), '{}') into v_franjas from (
    select h, least(coalesce(sum(extract(epoch from (
                least(coalesce(r.fin_real, r.fin), ((r.inicio at time zone 'Europe/Madrid')::date + make_interval(hours => h + 1)) at time zone 'Europe/Madrid')
              - greatest(r.check_in, ((r.inicio at time zone 'Europe/Madrid')::date + make_interval(hours => h)) at time zone 'Europe/Madrid'))) / 60)
                filter (where r.id is not null
                          and r.check_in < ((r.inicio at time zone 'Europe/Madrid')::date + make_interval(hours => h + 1)) at time zone 'Europe/Madrid'
                          and coalesce(r.fin_real, r.fin) > ((r.inicio at time zone 'Europe/Madrid')::date + make_interval(hours => h)) at time zone 'Europe/Madrid'),
              0) / greatest(v_n * 60.0 * 7, 1), 1.0) as ratio
      from generate_series(8, 21) h
      left join public.reservas r on r.tipo = 'puesto' and r.check_in is not null and r.inicio > v_desde7
     group by h) f;

  return jsonb_build_object(
    'ocupacion_efectiva', least(v_minutos / greatest(v_n * 14 * 60 * 7, 1), 1.0),
    'tasa_no_show', case when v_creadas = 0 then 0 else v_noshow::double precision / v_creadas end,
    'conversion', case when v_creadas = 0 then 0 else v_checkin::double precision / v_creadas end,
    'abandono_pausas', case when v_pausas = 0 then 0 else v_pausas_vencidas::double precision / v_pausas end,
    'ocupacion_actual_por_zona', v_zonas,
    'ocupacion_por_franja', v_franjas,
    'incidencias_abiertas', (select count(*) from public.incidencias where estado = 'abierta'),
    'reservas_analizadas', v_creadas);
end $$;

-- ============================================================================
-- Toque inteligente (CU-03): todo lo necesario para decidir la acción.
-- ============================================================================
create or replace function public.contexto_etiqueta(p_token text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := auth.uid();
  et public.etiquetas;
  o public.objetos;
  rec public.recursos;
  yo public.perfiles;
  r public.reservas;
  v_mia jsonb;
  v_sala jsonb;
  v_prestamo jsonb;
begin
  select * into et from public.etiquetas where token = p_token;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;

  if et.objeto_id is not null then
    select * into o from public.objetos where id = et.objeto_id;
    return jsonb_build_object(
      'tipo', 'objeto',
      'ficha', public.ficha_publica(p_token),
      'es_mio', v_uid is not null and o.dueno_id = v_uid,
      'rol', (select rol from public.perfiles where id = v_uid));
  end if;

  if v_uid is null then raise exception 'SIN_SESION'; end if;
  perform privado.refrescar_recurso(et.recurso_id);
  select * into rec from public.recursos where id = et.recurso_id and activo;
  if not found then raise exception 'ETIQUETA_DESCONOCIDA'; end if;
  select * into yo from public.perfiles where id = v_uid;

  if rec.tipo = 'puesto' then
    select to_jsonb(x) into v_mia from (
      select * from public.reservas
       where recurso_id = rec.id and usuario_id = v_uid and estado in ('reservado', 'ocupado', 'pausado') and fin > now()
       order by inicio limit 1) x;
  elsif rec.tipo = 'sala' then
    select * into r from public.reservas
     where recurso_id = rec.id and estado in ('reservado', 'ocupado', 'pausado')
       and tstzrange(inicio - interval '10 minutes', fin) @> now()
       and exists (select 1 from public.miembros_grupo m where m.reserva_id = reservas.id and m.usuario_id = v_uid)
     limit 1;
    if found then
      v_sala := jsonb_build_object(
        'reserva', to_jsonb(r),
        'miembros', (select jsonb_agg(to_jsonb(m) order by m.organizador desc, m.nombre)
                       from public.miembros_grupo m where m.reserva_id = r.id));
    end if;
  else
    select to_jsonb(p) into v_prestamo from public.prestamos p
     where p.recurso_id = rec.id and p.usuario_id = v_uid
       and (p.estado in ('activo', 'pendienteRevision') or (p.estado = 'reservado' and p.recoger_antes > now()))
     order by p.creado desc limit 1;
  end if;

  perform privado.evento('escaneo', rec.id, v_uid);
  return jsonb_build_object(
    'tipo', 'recurso',
    'recurso', to_jsonb(rec),
    'rol', yo.rol,
    'penalizado', coalesce(yo.bloqueado_hasta > now(), false),
    'pausas_hoy', privado.pausas_hoy_de(v_uid),
    'mi_reserva_aqui', v_mia,
    'tengo_otra_reserva_puesto', exists (
      select 1 from public.reservas
       where usuario_id = v_uid and tipo = 'puesto' and estado in ('reservado', 'ocupado', 'pausado')
         and recurso_id <> rec.id),
    'mi_sala_aqui', v_sala,
    'mi_prestamo', v_prestamo);
end $$;

-- ============================================================================
-- Cuenta y ajustes
-- ============================================================================
create or replace function public.set_ranking_visible(p_visible boolean)
returns void language sql security definer set search_path = '' as $$
  update public.perfiles set ranking_visible = p_visible where id = privado.uid();
$$;

create or replace function public.marcar_avisos_leidos()
returns void language sql security definer set search_path = '' as $$
  update public.avisos set leido = true where usuario_id = privado.uid() and not leido;
$$;

-- Derecho de supresión: borra la cuenta. Las reservas quedan sin usuario.
create or replace function public.eliminar_cuenta()
returns void language plpgsql security definer set search_path = '' as $$
declare v_uid uuid := privado.uid();
begin
  delete from auth.users where id = v_uid;
end $$;

-- Modo demo: tiempos reducidos a 1-2 minutos (apartado 1.3).
create or replace function public.set_modo_demo(p_demo boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform privado.uid();
  if p_demo then
    update public.ajustes set modo_demo = true, ventana_checkin_s = 60, duracion_pausa_s = 120,
      ventana_quorum_s = 120, reserva_material_s = 120, plazo_prestamo_s = 180, aviso_antes_s = 30,
      pomodoro_estudio_s = 120, pomodoro_descanso_s = 60 where id;
  else
    update public.ajustes set modo_demo = false, ventana_checkin_s = 900, duracion_pausa_s = 1800,
      ventana_quorum_s = 900, reserva_material_s = 1800, plazo_prestamo_s = 14400, aviso_antes_s = 300,
      pomodoro_estudio_s = 1500, pomodoro_descanso_s = 300 where id;
  end if;
end $$;

create or replace function public.set_simular_fuera_red(p_fuera boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform privado.uid();
  update public.ajustes set simular_fuera_red = p_fuera where id;
end $$;

-- ============================================================================
-- Permisos: solo usuarios con sesión, salvo la ficha pública y el aviso al dueño.
-- ============================================================================
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
grant execute on function public.ficha_publica(text) to anon;
grant execute on function public.avisar_dueno(text, text) to anon;
-- nuevo_usuario solo la usa el disparador.
revoke execute on function public.nuevo_usuario() from authenticated;
