-- PuestoUCO · 2. Seguridad: RLS, alta de perfiles, Realtime y Storage
-- RNF-06/07: los clientes solo leen; todo cambio de estado es una función RPC.
-- RNF-08: el mapa lee recursos.estado y nunca quién ocupa un puesto.

-- ---------------------------------------------------------------------------
-- Funciones auxiliares de las políticas (security definer para evitar
-- recursión entre reservas y miembros_grupo).
-- ---------------------------------------------------------------------------
create or replace function public.es_personal()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.perfiles where id = (select auth.uid()) and rol = 'personal');
$$;

create or replace function public.es_miembro(p_reserva uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.miembros_grupo
                 where reserva_id = p_reserva and usuario_id = (select auth.uid()));
$$;

-- ---------------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------------
alter table public.ajustes              enable row level security;
alter table public.perfiles             enable row level security;
alter table public.recursos             enable row level security;
alter table public.objetos              enable row level security;
alter table public.encontrados          enable row level security;
alter table public.etiquetas            enable row level security;
alter table public.reservas             enable row level security;
alter table public.miembros_grupo       enable row level security;
alter table public.prestamos            enable row level security;
alter table public.incidencias          enable row level security;
alter table public.incidencia_reportes  enable row level security;
alter table public.strikes              enable row level security;
alter table public.sesiones_estudio     enable row level security;
alter table public.alertas              enable row level security;
alter table public.avisos               enable row level security;
alter table public.avisos_enviados      enable row level security;
alter table public.eventos              enable row level security;

create policy "ajustes: lectura" on public.ajustes
  for select to authenticated using (true);

create policy "perfiles: el propio o el personal" on public.perfiles
  for select to authenticated using (id = (select auth.uid()) or (select public.es_personal()));

create policy "recursos: lectura" on public.recursos
  for select to authenticated using (true);

create policy "objetos: los propios" on public.objetos
  for select to authenticated using (dueno_id = (select auth.uid()));

create policy "encontrados: lectura" on public.encontrados
  for select to authenticated using (true);

-- etiquetas, incidencia_reportes y avisos_enviados: sin políticas (sin acceso).

create policy "reservas: propias o de mi grupo" on public.reservas
  for select to authenticated
  using (usuario_id = (select auth.uid()) or (tipo = 'sala' and public.es_miembro(id)));

create policy "miembros: de mis grupos" on public.miembros_grupo
  for select to authenticated using (public.es_miembro(reserva_id));

create policy "prestamos: propios o el personal" on public.prestamos
  for select to authenticated using (usuario_id = (select auth.uid()) or (select public.es_personal()));

create policy "incidencias: lectura" on public.incidencias
  for select to authenticated using (true);

create policy "strikes: propios" on public.strikes
  for select to authenticated using (usuario_id = (select auth.uid()));

create policy "sesiones: propias" on public.sesiones_estudio
  for select to authenticated using (usuario_id = (select auth.uid()));

create policy "alertas: propias" on public.alertas
  for select to authenticated using (usuario_id = (select auth.uid()));

create policy "avisos: propios" on public.avisos
  for select to authenticated using (usuario_id = (select auth.uid()));

create policy "eventos: el personal" on public.eventos
  for select to authenticated using ((select public.es_personal()));

-- Sin escritura directa desde los clientes.
revoke insert, update, delete, truncate on all tables in schema public from anon, authenticated;
revoke all on all tables in schema public from anon;

-- ---------------------------------------------------------------------------
-- Alta de usuarios: solo correo institucional y perfil automático (RF-01).
-- ---------------------------------------------------------------------------
create or replace function public.nuevo_usuario()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.email is null or new.email !~* '@uco\.es$' then
    raise exception 'CORREO_NO_INSTITUCIONAL';
  end if;
  insert into public.perfiles (id, nombre, email)
  values (new.id,
          coalesce(nullif(trim(new.raw_user_meta_data ->> 'nombre'), ''), split_part(new.email, '@', 1)),
          lower(new.email));
  return new;
end;
$$;

create trigger al_crear_usuario
  after insert on auth.users
  for each row execute function public.nuevo_usuario();

-- ---------------------------------------------------------------------------
-- Realtime: el mapa y las pantallas se actualizan sin recargar (RF-07).
-- Realtime respeta RLS: cada usuario solo recibe los cambios que puede leer.
-- ---------------------------------------------------------------------------
alter publication supabase_realtime add table
  public.ajustes, public.perfiles, public.recursos, public.reservas, public.miembros_grupo,
  public.prestamos, public.incidencias, public.strikes, public.sesiones_estudio,
  public.alertas, public.avisos, public.objetos, public.encontrados;

-- ---------------------------------------------------------------------------
-- Storage: fotos de incidencias y objetos. Solo usuarios con sesión suben
-- imágenes; solo las ven el autor y el personal.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotos', 'fotos', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "fotos: subir con sesión" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'fotos' and (storage.foldername(name))[1] = (select auth.uid())::text);

create policy "fotos: ver las propias o el personal" on storage.objects
  for select to authenticated
  using (bucket_id = 'fotos'
         and ((storage.foldername(name))[1] = (select auth.uid())::text or (select public.es_personal())));
