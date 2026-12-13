-- PuestoUCO · 9. Cada usuario ve solo los tokens de sus propios objetos
-- (para abrir su ficha pública). Los tokens de puestos, salas y material
-- siguen ocultos.
grant select on public.etiquetas to authenticated;
create policy "etiquetas: de mis objetos" on public.etiquetas
  for select to authenticated
  using (objeto_id is not null
         and exists (select 1 from public.objetos o where o.id = objeto_id and o.dueno_id = (select auth.uid())));

-- Permite al personal rellenar el mapa antes de una demo también desde la app.
grant execute on function public.demo_rellenar_mapa() to authenticated;
