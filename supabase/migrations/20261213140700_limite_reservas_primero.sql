-- PuestoUCO · 8. El límite de una reserva de puesto por persona se comprueba
-- antes del solape, para dar el mensaje correcto (Test-05). El índice único
-- una_reserva_activa sigue garantizándolo ante peticiones simultáneas.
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
