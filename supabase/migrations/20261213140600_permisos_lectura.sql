-- PuestoUCO · 7. Permiso de lectura explícito para usuarios con sesión.
-- RLS decide qué filas ve cada uno. etiquetas, incidencia_reportes y
-- avisos_enviados quedan sin permiso: solo las usan las funciones.
grant usage on schema public to authenticated;
grant select on
  public.ajustes, public.perfiles, public.recursos, public.objetos, public.encontrados,
  public.reservas, public.miembros_grupo, public.prestamos, public.incidencias,
  public.strikes, public.sesiones_estudio, public.alertas, public.avisos, public.eventos
to authenticated;
revoke all on public.etiquetas, public.incidencia_reportes, public.avisos_enviados from anon, authenticated;
