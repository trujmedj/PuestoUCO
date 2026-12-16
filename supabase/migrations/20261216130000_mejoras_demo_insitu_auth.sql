-- PuestoUCO · 12. Mejoras: reserva in situ atómica, usuarios de demo y
-- validación de correo duplicado en el registro.

-- ---------------------------------------------------------------------------
-- 1. Ocupar un puesto in situ (NFC / QR) en una sola transacción atómica:
--    usa el reloj del servidor (now()) para evitar desfases con el móvil y
--    comprueba la red antes de insertar (no deja reservas canceladas si falla).
-- ---------------------------------------------------------------------------
create or replace function public.ocupar_puesto(p_recurso uuid, p_minutos int)
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  aj public.ajustes := privado.ajustes();
  rec public.recursos;
  ini timestamptz := now();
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
  if p_minutos is null or p_minutos < 15 or p_minutos * 60 > aj.max_duracion_s then
    raise exception 'DURACION';
  end if;
  perform privado.comprobar_red();
  per := tstzrange(ini, ini + make_interval(mins => p_minutos));
  perform privado.comprobar_horario(lower(per), upper(per));
  if rec.bloqueo is not null and rec.bloqueo && per then raise exception 'BLOQUEADO'; end if;
  begin
    insert into public.reservas (usuario_id, recurso_id, tipo, periodo, estado, check_in)
    values (v_uid, p_recurso, 'puesto', per, 'ocupado', ini)
    returning * into r;
  exception
    when exclusion_violation then raise exception 'YA_RESERVADO';
    when unique_violation then raise exception 'LIMITE_RESERVAS';
  end;
  perform privado.evento('reserva_creada', p_recurso, v_uid);
  perform privado.evento('check_in', p_recurso, v_uid);
  perform privado.refrescar_recurso(p_recurso);
  return r;
end $$;

-- ---------------------------------------------------------------------------
-- 2. Tolerancia de 1 minuto en hacer_check_in ante pequeños desfases entre el
--    reloj del móvil y el del servidor al reservar «Ahora mismo».
-- ---------------------------------------------------------------------------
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
  if now() < r.inicio - interval '1 minute' then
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

-- ---------------------------------------------------------------------------
-- 3. Lista de usuarios registrados para el desplegable de demos en el login
--    (solo nombre, correo y rol; callable sin sesión).
-- ---------------------------------------------------------------------------
create or replace function public.usuarios_demo()
returns table (nombre text, email text, rol text)
language sql stable security definer set search_path = '' as $$
  select p.nombre, p.email, p.rol
    from public.perfiles p
   order by case when p.rol = 'personal' then 0 else 1 end, lower(p.nombre);
$$;

-- ---------------------------------------------------------------------------
-- 4. Comprobar si un correo ya está registrado (en auth.users o perfiles),
--    para rechazar registros duplicados antes de llamar a signUp.
-- ---------------------------------------------------------------------------
create or replace function public.correo_registrado(p_email text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from auth.users where lower(email) = lower(trim(coalesce(p_email, '')))
  ) or exists (
    select 1 from public.perfiles where lower(email) = lower(trim(coalesce(p_email, '')))
  );
$$;

-- ---------------------------------------------------------------------------
-- 5. Ampliar reserva hasta el cierre de la biblioteca sin el tope fijo de
--    240 min (el límite real lo marca privado.cierre_de(r.inicio)).
-- ---------------------------------------------------------------------------
create or replace function public.ampliar_reserva(p_reserva uuid, p_minutos int)
returns public.reservas language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  r public.reservas;
  rec public.recursos;
  tramo tstzrange;
  v_cierra timestamptz;
begin
  if p_minutos is null or p_minutos <= 0 or p_minutos > 1440 then raise exception 'DURACION'; end if;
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

revoke execute on function public.ocupar_puesto(uuid, int) from public, anon;
grant execute on function public.ocupar_puesto(uuid, int) to authenticated;

revoke execute on function public.hacer_check_in(uuid) from public, anon;
grant execute on function public.hacer_check_in(uuid) to authenticated;

revoke execute on function public.ampliar_reserva(uuid, int) from public, anon;
grant execute on function public.ampliar_reserva(uuid, int) to authenticated;

revoke execute on function public.usuarios_demo() from public;
grant execute on function public.usuarios_demo() to anon, authenticated;

revoke execute on function public.correo_registrado(text) from public;
grant execute on function public.correo_registrado(text) to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6. RPC consolidada para la pantalla de inicio (1 viaje de red en lugar de 5).
-- ---------------------------------------------------------------------------
create or replace function public.resumen_inicio()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  v_puestos int;
  v_salas int;
  v_material int;
  v_objetos int;
  v_perdidos int;
  v_avisos int;
  v_incidencias int := 0;
  v_sesiones jsonb;
begin
  select count(*) filter (where tipo = 'puesto' and estado = 'libre'),
         count(*) filter (where tipo = 'sala' and estado = 'libre'),
         count(*) filter (where tipo = 'material' and estado_material = 'disponible')
    into v_puestos, v_salas, v_material
    from public.recursos
   where activo;

  select count(*), count(*) filter (where perdido)
    into v_objetos, v_perdidos
    from public.objetos
   where dueno_id = v_uid;

  select count(*) into v_avisos
    from public.avisos
   where usuario_id = v_uid and not leido;

  if privado.es_personal(v_uid) then
    select count(*) into v_incidencias
      from public.incidencias
     where estado = 'abierta';
  end if;

  select coalesce(jsonb_agg(to_jsonb(s) order by s.inicio desc), '[]'::jsonb)
    into v_sesiones
    from (
      select usuario_id, inicio, minutos, pomodoro
        from public.sesiones_estudio
       where usuario_id = v_uid
       order by inicio desc
       limit 500
    ) s;

  return jsonb_build_object(
    'puestos_libres', coalesce(v_puestos, 0),
    'salas_libres', coalesce(v_salas, 0),
    'material_disponible', coalesce(v_material, 0),
    'mis_objetos', coalesce(v_objetos, 0),
    'objetos_perdidos', coalesce(v_perdidos, 0),
    'avisos_no_leidos', coalesce(v_avisos, 0),
    'incidencias_abiertas', coalesce(v_incidencias, 0),
    'sesiones', v_sesiones
  );
end $$;

revoke execute on function public.resumen_inicio() from public, anon;
grant execute on function public.resumen_inicio() to authenticated;

-- ---------------------------------------------------------------------------
-- 7. Refresco masivo de recursos basado en conjuntos (1 UPDATE en lugar de
--    un bucle fila a fila cada minuto en pg_cron).
-- ---------------------------------------------------------------------------
create or replace function privado.refrescar_todos_recursos()
returns void language sql set search_path = '' as $$
  with ahora as (select now() as t),
  res_actual as (
    select distinct on (r.recurso_id) r.recurso_id, r.estado
      from public.reservas r, ahora
     where r.estado in ('reservado', 'ocupado', 'pausado')
       and r.periodo @> ahora.t
     order by r.recurso_id, r.inicio
  ),
  prest_actual as (
    select p.recurso_id,
           bool_or(p.estado = 'activo' and p.plazo < ahora.t) as hay_retraso,
           bool_or(p.estado in ('activo', 'pendienteRevision')) as hay_prestado,
           bool_or(p.estado = 'reservado' and p.recoger_antes > ahora.t) as hay_reservado
      from public.prestamos p, ahora
     where p.estado in ('reservado', 'activo', 'pendienteRevision')
     group by p.recurso_id
  ),
  inc_abiertas as (
    select i.recurso_id, count(*)::int as total
      from public.incidencias i
     where i.estado = 'abierta'
     group by i.recurso_id
  ),
  calculado as (
    select rec.id,
           case
             when rec.bloqueo is not null and rec.bloqueo @> ahora.t then 'bloqueado'
             when ra.estado is not null then ra.estado
             else 'libre'
           end as v_estado,
           case
             when rec.tipo <> 'material' then 'disponible'
             when rec.en_mantenimiento then 'mantenimiento'
             when coalesce(pa.hay_retraso, false) then 'retrasado'
             when coalesce(pa.hay_prestado, false) then 'prestado'
             when coalesce(pa.hay_reservado, false) then 'reservado'
             else 'disponible'
           end as v_mat,
           coalesce(ia.total, 0) as v_inc
      from public.recursos rec
      cross join ahora
      left join res_actual ra on ra.recurso_id = rec.id
      left join prest_actual pa on pa.recurso_id = rec.id
      left join inc_abiertas ia on ia.recurso_id = rec.id
     where rec.activo
  )
  update public.recursos rec
     set estado = c.v_estado,
         estado_material = c.v_mat,
         incidencias_abiertas = c.v_inc,
         actualizado = now()
    from calculado c
   where rec.id = c.id
     and (rec.estado, rec.estado_material, rec.incidencias_abiertas)
         is distinct from (c.v_estado, c.v_mat, c.v_inc);
$$;

create or replace function privado.procesar_vencimientos()
returns void language plpgsql set search_path = '' as $$
declare
  aj public.ajustes := privado.ajustes();
  r record;
  p record;
  m record;
  v_llegadas int;
  v_queda interval;
begin
  -- 1. Puestos reservados sin check-in: no-show, strike y posible penalización.
  for r in select res.*, rc.codigo from public.reservas res join public.recursos rc on rc.id = res.recurso_id
            where res.tipo = 'puesto' and res.estado = 'reservado'
              and now() > res.inicio + privado.seg(aj.ventana_checkin_s) loop
    perform privado.cerrar_reserva(r.id, 'noShow');
    perform privado.avisar(r.usuario_id, 'Reserva liberada',
      format('No hiciste check-in a tiempo en el puesto %s. Se ha sumado un strike.', r.codigo), true);
    perform privado.sumar_strike(r.usuario_id, 'noShow', r.codigo);
  end loop;

  -- 2. Pausas vencidas (la del pomodoro se reanuda sola).
  for r in select res.*, rc.codigo from public.reservas res join public.recursos rc on rc.id = res.recurso_id
            where res.estado = 'pausado' and res.pausa_hasta <= now() loop
    if r.pausa_pomodoro then
      update public.reservas set estado = 'ocupado', pausa_hasta = null, pausa_pomodoro = false where id = r.id;
    else
      perform privado.cerrar_reserva(r.id, 'pausaVencida');
      perform privado.avisar(r.usuario_id, 'Pausa vencida',
        format('No volviste a tiempo y el puesto %s se ha liberado.', r.codigo), true);
    end if;
  end loop;

  -- 3. Salas sin quórum al terminar la ventana de llegada.
  for r in select res.*, rc.nombre from public.reservas res join public.recursos rc on rc.id = res.recurso_id
            where res.tipo = 'sala' and res.estado = 'reservado'
              and now() > res.inicio + privado.seg(aj.ventana_quorum_s) loop
    select count(*) into v_llegadas from public.miembros_grupo where reserva_id = r.id and estado = 'llegado';
    if v_llegadas < r.quorum then
      perform privado.cerrar_reserva(r.id, 'sinQuorum');
      for m in select usuario_id from public.miembros_grupo where reserva_id = r.id loop
        perform privado.avisar(m.usuario_id, 'Sala liberada',
          format('No se alcanzó el quórum a tiempo y %s se ha liberado.', r.nombre), true);
      end loop;
    end if;
  end loop;

  -- 4. Reservas que han llegado a su hora de fin.
  for r in select res.*, rc.codigo from public.reservas res join public.recursos rc on rc.id = res.recurso_id
            where res.estado in ('reservado', 'ocupado', 'pausado') and res.fin <= now() loop
    perform privado.cerrar_reserva(r.id, 'finTiempo');
    if r.tipo = 'puesto' then
      perform privado.avisar(r.usuario_id, 'Reserva terminada', format('Ha terminado tu reserva del puesto %s.', r.codigo));
    end if;
  end loop;

  -- 5. Material: reservas sin recoger y préstamos retrasados.
  for p in select pr.*, rc.nombre from public.prestamos pr join public.recursos rc on rc.id = pr.recurso_id
            where pr.estado = 'reservado' and pr.recoger_antes <= now() loop
    update public.prestamos set estado = 'caducado' where id = p.id;
    perform privado.avisar(p.usuario_id, 'Reserva de material caducada', format('No recogiste %s a tiempo.', p.nombre));
  end loop;
  for p in select pr.*, rc.nombre from public.prestamos pr join public.recursos rc on rc.id = pr.recurso_id
            where pr.estado = 'activo' and pr.plazo < now() loop
    insert into public.avisos_enviados (clave) values ('retraso_' || p.id) on conflict do nothing;
    if found then
      perform privado.avisar(p.usuario_id, 'Préstamo retrasado',
        format('Ha vencido el plazo de %s. Devuélvelo cuanto antes.', p.nombre), true);
    end if;
  end loop;

  -- 6. Alertas de hueco caducadas.
  update public.alertas set activa = false where activa and hasta <= now();

  -- 7. RF-06: avisos antes de que venza algo (en el móvil, además, notificación local).
  v_queda := greatest(privado.seg(aj.aviso_antes_s), interval '60 seconds');
  for r in select res.*, rc.codigo,
                  case
                    when res.estado = 'reservado' and res.tipo = 'puesto' then res.inicio + privado.seg(aj.ventana_checkin_s)
                    when res.estado = 'pausado' and not res.pausa_pomodoro then res.pausa_hasta
                    when res.estado = 'ocupado' then res.fin
                  end as vence
             from public.reservas res join public.recursos rc on rc.id = res.recurso_id
            where res.estado in ('reservado', 'ocupado', 'pausado') and res.inicio <= now() loop
    if r.vence is not null and r.vence > now() and r.vence - now() <= v_queda then
      insert into public.avisos_enviados (clave)
      values (r.estado || '_' || r.id || '_' || extract(epoch from r.vence)::bigint) on conflict do nothing;
      if found then
        perform privado.avisar(r.usuario_id,
          case r.estado when 'reservado' then 'Vence tu check-in' when 'pausado' then 'Vence tu pausa'
                        else 'Tu reserva termina pronto' end,
          case r.estado when 'reservado' then format('Toca la etiqueta del puesto %s o perderás la reserva.', r.codigo)
                        when 'pausado' then format('Vuelve al puesto %s y toca la etiqueta para reanudar.', r.codigo)
                        else 'Puedes ampliarla si la franja siguiente está libre.' end,
          true);
      end if;
    end if;
  end loop;
  for p in select pr.*, rc.nombre from public.prestamos pr join public.recursos rc on rc.id = pr.recurso_id
            where pr.estado = 'activo' and pr.plazo > now() and pr.plazo - now() <= v_queda loop
    insert into public.avisos_enviados (clave) values ('plazo_' || p.id) on conflict do nothing;
    if found then
      perform privado.avisar(p.usuario_id, 'Devuelve el material',
        format('Vence el plazo de %s. Un retraso suma un strike.', p.nombre), true);
    end if;
  end loop;

  -- 8. Estados visibles en una sola operación basada en conjuntos.
  perform privado.refrescar_todos_recursos();

  delete from public.avisos_enviados where fecha < now() - interval '2 days';
end $$;

-- ---------------------------------------------------------------------------
-- 8. Índices parciales para analíticas, pg_cron y resumen de inicio.
-- ---------------------------------------------------------------------------
create index if not exists reservas_analitica_checkin
  on public.reservas (tipo, inicio) where check_in is not null;

create index if not exists prestamos_activos_plazo
  on public.prestamos (plazo) where estado = 'activo';

create index if not exists prestamos_reservados_recoger
  on public.prestamos (recoger_antes) where estado = 'reservado';

create index if not exists avisos_no_leidos
  on public.avisos (usuario_id) where not leido;

-- ---------------------------------------------------------------------------
-- 9. Administración de objetos personales (editar, cambiar/quitar etiqueta NFC
--    y eliminar), siempre que el objeto no esté marcado como perdido.
-- ---------------------------------------------------------------------------
create or replace function public.modificar_objeto(
  p_objeto uuid, p_nombre text, p_categoria text, p_descripcion text default '')
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  o public.objetos;
begin
  if trim(coalesce(p_nombre, '')) = '' then raise exception 'NOMBRE'; end if;
  select * into o from public.objetos where id = p_objeto and dueno_id = v_uid for update;
  if not found then raise exception 'NO_ES_TUYA'; end if;
  if o.perdido then raise exception 'OBJETO_PERDIDO'; end if;
  update public.objetos
     set nombre = trim(p_nombre),
         categoria = coalesce(nullif(trim(coalesce(p_categoria, '')), ''), 'otro'),
         descripcion = left(trim(coalesce(p_descripcion, '')), 300)
   where id = p_objeto;
  perform privado.evento('objeto_modificado', null, v_uid);
end $$;

create or replace function public.vincular_etiqueta_objeto(p_objeto uuid, p_token text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  o public.objetos;
  v_token text := nullif(trim(coalesce(p_token, '')), '');
begin
  select * into o from public.objetos where id = p_objeto and dueno_id = v_uid for update;
  if not found then raise exception 'NO_ES_TUYA'; end if;
  if o.perdido then raise exception 'OBJETO_PERDIDO'; end if;
  if v_token is not null then
    if v_token !~ '^[A-Za-z0-9_-]{6,64}$' then raise exception 'TOKEN'; end if;
    if exists (select 1 from public.etiquetas where token = v_token and objeto_id is distinct from p_objeto) then
      raise exception 'ETIQUETA_EN_USO';
    end if;
    delete from public.etiquetas where objeto_id = p_objeto;
    insert into public.etiquetas (token, objeto_id) values (v_token, p_objeto);
    perform privado.evento('objeto_etiqueta_vinculada', null, v_uid);
  else
    delete from public.etiquetas where objeto_id = p_objeto;
    perform privado.evento('objeto_etiqueta_eliminada', null, v_uid);
  end if;
end $$;

create or replace function public.eliminar_objeto(p_objeto uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_uid uuid := privado.uid();
  o public.objetos;
begin
  select * into o from public.objetos where id = p_objeto and dueno_id = v_uid for update;
  if not found then raise exception 'NO_ES_TUYA'; end if;
  if o.perdido then raise exception 'OBJETO_PERDIDO'; end if;
  delete from public.objetos where id = p_objeto;
  perform privado.evento('objeto_eliminado', null, v_uid);
end $$;

revoke execute on function public.modificar_objeto(uuid, text, text, text) from public, anon;
grant execute on function public.modificar_objeto(uuid, text, text, text) to authenticated;

revoke execute on function public.vincular_etiqueta_objeto(uuid, text) from public, anon;
grant execute on function public.vincular_etiqueta_objeto(uuid, text) to authenticated;

revoke execute on function public.eliminar_objeto(uuid) from public, anon;
grant execute on function public.eliminar_objeto(uuid) to authenticated;
