-- Datos públicos para la web de GitHub Pages (docs/). Solo números y estados:
-- nunca quién ocupa o reserva un recurso.

-- Ocupación de la biblioteca ahora mismo (portada de la web).
create or replace function public.ocupacion_publica()
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'actualizado', now(),
    'apertura', to_char(a.hora_apertura, 'HH24:MI'),
    'cierre', to_char(a.hora_cierre, 'HH24:MI'),
    'abierta', (now() at time zone 'Europe/Madrid')::time between a.hora_apertura and a.hora_cierre,
    'zonas', coalesce((
      select jsonb_agg(jsonb_build_object('zona', z.zona, 'libres', z.libres, 'total', z.total) order by z.zona)
        from (select r.zona,
                     count(*) filter (where r.estado = 'libre') as libres,
                     count(*) as total
                from public.recursos r
               where r.tipo = 'puesto' and r.activo
               group by r.zona) z), '[]'::jsonb),
    'salas', (select jsonb_build_object('libres', count(*) filter (where r.estado = 'libre'), 'total', count(*))
                from public.recursos r where r.tipo = 'sala' and r.activo),
    'material', (select jsonb_build_object('disponibles', count(*) filter (where r.estado_material = 'disponible'),
                                           'total', count(*))
                   from public.recursos r where r.tipo = 'material' and r.activo))
  from public.ajustes a;
$$;

-- Ficha pública de un puesto, sala o material a partir del token de su
-- etiqueta. Devuelve null si el token no es de un recurso.
create or replace function public.recurso_publico(p_token text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'tipo', r.tipo,
    'codigo', r.codigo,
    'nombre', r.nombre,
    'zona', r.zona,
    'planta', r.planta,
    'caracteristicas', to_jsonb(r.caracteristicas),
    'capacidad', r.capacidad,
    'categoria', r.categoria,
    'estado', case when r.tipo = 'material' then r.estado_material
                   when not r.activo or r.en_mantenimiento then 'bloqueado'
                   else r.estado end,
    -- Próxima reserva de hoy (solo la hora), para saber hasta cuándo está libre.
    'proxima_reserva', (select to_char(min(re.inicio) at time zone 'Europe/Madrid', 'HH24:MI')
                          from public.reservas re
                         where re.recurso_id = r.id
                           and re.estado = 'reservado'
                           and re.inicio > now()
                           and re.inicio < date_trunc('day', now() at time zone 'Europe/Madrid')
                                           at time zone 'Europe/Madrid' + interval '1 day'))
  from public.etiquetas et
  join public.recursos r on r.id = et.recurso_id
  where et.token = p_token;
$$;

revoke execute on function public.ocupacion_publica() from public;
revoke execute on function public.recurso_publico(text) from public;
grant execute on function public.ocupacion_publica() to anon, authenticated;
grant execute on function public.recurso_publico(text) to anon, authenticated;
