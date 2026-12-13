-- PuestoUCO · 5. procesar_vencimientos() cada minuto con pg_cron (CU-10, CU-17)
-- RNF-05: los vencimientos los decide el reloj del servidor.

create extension if not exists pg_cron;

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

  -- 8. Estados visibles (reservas futuras que empiezan, bloqueos que terminan...).
  for r in select id from public.recursos where activo loop
    perform privado.refrescar_recurso(r.id);
  end loop;

  delete from public.avisos_enviados where fecha < now() - interval '2 days';
end $$;

select cron.schedule('procesar-vencimientos', '* * * * *', $$select privado.procesar_vencimientos()$$);
