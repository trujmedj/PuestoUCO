-- PuestoUCO · 1. Esquema (memoria, apartados 1.4.2 y 1.4.3)
-- Todas las escrituras de los clientes pasan por funciones RPC (RNF-07):
-- las tablas solo tienen políticas de lectura.

create extension if not exists btree_gist with schema extensions;

-- ---------------------------------------------------------------------------
-- Ajustes: una sola fila con los parámetros configurables (en segundos).
-- ---------------------------------------------------------------------------
create table public.ajustes (
  id                   boolean primary key default true check (id),
  modo_demo            boolean not null default false,
  ventana_checkin_s    int not null default 900,
  duracion_pausa_s     int not null default 1800,
  max_duracion_s       int not null default 14400,
  ventana_quorum_s     int not null default 900,
  reserva_material_s   int not null default 1800,
  plazo_prestamo_s     int not null default 14400,
  aviso_antes_s        int not null default 300,
  validez_alerta_s     int not null default 7200,
  pomodoro_estudio_s   int not null default 1500,
  pomodoro_descanso_s  int not null default 300,
  bloqueo_s            int not null default 172800,
  ventana_noshows_s    int not null default 1209600,
  max_pausas_dia       int not null default 2,
  no_shows_bloqueo     int not null default 3,
  quorum_sala          int not null default 2,
  -- Antifraude nivel 2: comprobar que la petición sale de la red de la UCO.
  comprobar_red        boolean not null default false,
  redes_universidad    cidr[] not null default '{150.214.0.0/16}',
  -- Solo para la demo: fuerza el rechazo por red.
  simular_fuera_red    boolean not null default false
);
insert into public.ajustes default values;

-- ---------------------------------------------------------------------------
-- Usuarios
-- ---------------------------------------------------------------------------
create table public.perfiles (
  id               uuid primary key references auth.users (id) on delete cascade,
  nombre           text not null,
  email            text not null unique,
  rol              text not null default 'estudiante' check (rol in ('estudiante', 'personal')),
  bloqueado_hasta  timestamptz,
  ranking_visible  boolean not null default false,
  token_fcm        text,
  creado           timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Recursos: puestos, salas y material. El estado lo mantienen las funciones
-- y pg_cron para que la app pueda suscribirse por Realtime (mapa en vivo).
-- ---------------------------------------------------------------------------
create table public.recursos (
  id                    uuid primary key default gen_random_uuid(),
  tipo                  text not null check (tipo in ('puesto', 'sala', 'material')),
  codigo                text not null unique,
  nombre                text not null,
  zona                  text not null default '',
  planta                text not null default '',
  fila                  int not null default 0,
  columna               int not null default 0,
  caracteristicas       text[] not null default '{}',
  capacidad             int not null default 1,
  categoria             text not null default '',
  activo                boolean not null default true,
  bloqueo               tstzrange,
  bloqueo_inicio        timestamptz generated always as (lower(bloqueo)) stored,
  bloqueo_fin           timestamptz generated always as (upper(bloqueo)) stored,
  motivo_bloqueo        text,
  en_mantenimiento      boolean not null default false,
  estado                text not null default 'libre'
                          check (estado in ('libre', 'reservado', 'ocupado', 'pausado', 'bloqueado')),
  estado_material       text not null default 'disponible'
                          check (estado_material in ('disponible', 'reservado', 'prestado', 'retrasado', 'mantenimiento')),
  incidencias_abiertas  int not null default 0,
  actualizado           timestamptz not null default now()
);
create index recursos_tipo_zona on public.recursos (tipo, zona);

-- ---------------------------------------------------------------------------
-- Objetos personales y encontrados
-- ---------------------------------------------------------------------------
create table public.objetos (
  id           uuid primary key default gen_random_uuid(),
  dueno_id     uuid not null references public.perfiles (id) on delete cascade,
  nombre       text not null,
  categoria    text not null default 'otro',
  descripcion  text not null default '',
  perdido      boolean not null default false,
  creado       timestamptz not null default now()
);
create index objetos_dueno on public.objetos (dueno_id);

create table public.encontrados (
  id           uuid primary key default gen_random_uuid(),
  categoria    text not null,
  descripcion  text not null,
  lugar        text not null,
  fecha        timestamptz not null default now(),
  entregado    boolean not null default false
);

-- ---------------------------------------------------------------------------
-- Etiquetas: token aleatorio grabado en la pegatina. Tabla aparte y sin
-- políticas de lectura: los clientes nunca ven los tokens de otros recursos.
-- ---------------------------------------------------------------------------
create table public.etiquetas (
  token       text primary key check (token ~ '^[A-Za-z0-9_-]{6,64}$'),
  recurso_id  uuid unique references public.recursos (id) on delete cascade,
  objeto_id   uuid unique references public.objetos (id) on delete cascade,
  check (num_nonnulls(recurso_id, objeto_id) = 1)
);

-- ---------------------------------------------------------------------------
-- Reservas de puestos y salas. usuario_id pasa a null si se borra la cuenta
-- (derecho de supresión): la reserva se conserva seudonimizada para los KPI.
-- ---------------------------------------------------------------------------
create table public.reservas (
  id              uuid primary key default gen_random_uuid(),
  usuario_id      uuid references public.perfiles (id) on delete set null,
  recurso_id      uuid not null references public.recursos (id) on delete cascade,
  tipo            text not null check (tipo in ('puesto', 'sala')),
  periodo         tstzrange not null check (not isempty(periodo)),
  inicio          timestamptz generated always as (lower(periodo)) stored,
  fin             timestamptz generated always as (upper(periodo)) stored,
  estado          text not null default 'reservado'
                    check (estado in ('reservado', 'ocupado', 'pausado', 'finalizada', 'liberada', 'cancelada')),
  creada          timestamptz not null default now(),
  check_in        timestamptz,
  pausas_usadas   int not null default 0,
  pausa_hasta     timestamptz,
  pausa_pomodoro  boolean not null default false,
  motivo          text check (motivo in ('usuario', 'noShow', 'pausaVencida', 'finTiempo', 'bloqueo', 'sinQuorum')),
  quorum          int not null default 0,
  fin_real        timestamptz,
  -- RNF-04: dos reservas activas del mismo recurso no pueden solaparse.
  constraint sin_solapes exclude using gist (recurso_id with =, periodo with &&)
    where (estado in ('reservado', 'ocupado', 'pausado'))
);
-- Una reserva de puesto activa por persona (las de sala no cuentan).
create unique index una_reserva_activa on public.reservas (usuario_id)
  where tipo = 'puesto' and estado in ('reservado', 'ocupado', 'pausado');
create index reservas_recurso_inicio on public.reservas (recurso_id, inicio);
create index reservas_usuario on public.reservas (usuario_id, inicio desc);
create index reservas_activas on public.reservas (estado) where estado in ('reservado', 'ocupado', 'pausado');

create table public.miembros_grupo (
  reserva_id   uuid not null references public.reservas (id) on delete cascade,
  usuario_id   uuid not null references public.perfiles (id) on delete cascade,
  nombre       text not null,
  email        text not null,
  estado       text not null default 'pendiente' check (estado in ('pendiente', 'aceptado', 'llegado')),
  organizador  boolean not null default false,
  llegada      timestamptz,
  primary key (reserva_id, usuario_id)
);
create index miembros_usuario on public.miembros_grupo (usuario_id);

-- ---------------------------------------------------------------------------
-- Préstamos de material
-- ---------------------------------------------------------------------------
create table public.prestamos (
  id             uuid primary key default gen_random_uuid(),
  recurso_id     uuid not null references public.recursos (id) on delete cascade,
  usuario_id     uuid references public.perfiles (id) on delete set null,
  estado         text not null check (estado in ('reservado', 'activo', 'pendienteRevision', 'cerrado', 'caducado')),
  creado         timestamptz not null default now(),
  recoger_antes  timestamptz,
  inicio         timestamptz,
  plazo          timestamptz,
  devolucion     timestamptz,
  con_retraso    boolean not null default false,
  con_danos      boolean not null default false
);
create index prestamos_recurso on public.prestamos (recurso_id) where estado in ('reservado', 'activo', 'pendienteRevision');
create index prestamos_usuario on public.prestamos (usuario_id);

-- ---------------------------------------------------------------------------
-- Incidencias de puestos y material
-- ---------------------------------------------------------------------------
create table public.incidencias (
  id              uuid primary key default gen_random_uuid(),
  recurso_id      uuid not null references public.recursos (id) on delete cascade,
  tipo            text not null check (tipo in ('enchufe', 'silla', 'mesa', 'luz', 'limpieza', 'otro', 'material')),
  descripcion     text not null default '',
  foto_path       text,
  utilizable      boolean not null default true,
  confirmaciones  int not null default 1,
  estado          text not null default 'abierta' check (estado in ('abierta', 'resuelta')),
  apertura        timestamptz not null default now(),
  cierre          timestamptz
);
-- RF-19: una incidencia abierta por tipo y recurso.
create unique index incidencia_abierta_unica on public.incidencias (recurso_id, tipo) where estado = 'abierta';

create table public.incidencia_reportes (
  incidencia_id  uuid not null references public.incidencias (id) on delete cascade,
  usuario_id     uuid not null references public.perfiles (id) on delete cascade,
  fecha          timestamptz not null default now(),
  primary key (incidencia_id, usuario_id)
);
create index incidencia_reportes_usuario on public.incidencia_reportes (usuario_id);

-- ---------------------------------------------------------------------------
-- Strikes, estudio, alertas, avisos y auditoría
-- ---------------------------------------------------------------------------
create table public.strikes (
  id              bigint generated always as identity primary key,
  usuario_id      uuid not null references public.perfiles (id) on delete cascade,
  fecha           timestamptz not null default now(),
  motivo          text not null check (motivo in ('noShow', 'retraso')),
  recurso_codigo  text not null default ''
);
create index strikes_usuario on public.strikes (usuario_id, fecha desc);

create table public.sesiones_estudio (
  id          bigint generated always as identity primary key,
  usuario_id  uuid not null references public.perfiles (id) on delete cascade,
  inicio      timestamptz not null,
  minutos     int not null check (minutos > 0),
  pomodoro    boolean not null default false
);
create index sesiones_usuario on public.sesiones_estudio (usuario_id, inicio desc);

create table public.alertas (
  id          uuid primary key default gen_random_uuid(),
  usuario_id  uuid not null references public.perfiles (id) on delete cascade,
  zona        text not null,
  filtros     text[] not null default '{}',
  creada      timestamptz not null default now(),
  hasta       timestamptz not null,
  activa      boolean not null default true
);
create index alertas_zona on public.alertas (zona) where activa;
create index alertas_usuario on public.alertas (usuario_id);

create table public.avisos (
  id          uuid primary key default gen_random_uuid(),
  usuario_id  uuid not null references public.perfiles (id) on delete cascade,
  titulo      text not null,
  cuerpo      text not null,
  fecha       timestamptz not null default now(),
  leido       boolean not null default false,
  importante  boolean not null default false
);
create index avisos_usuario on public.avisos (usuario_id, fecha desc);

-- Evita repetir los avisos de «vence en 5 min».
create table public.avisos_enviados (
  clave  text primary key,
  fecha  timestamptz not null default now()
);

-- Auditoría con identificadores seudonimizados (base de los KPI).
create table public.eventos (
  id                 bigint generated always as identity primary key,
  tipo               text not null,
  fecha              timestamptz not null default now(),
  usuario_seudonimo  text,
  recurso_id         uuid references public.recursos (id) on delete set null
);
create index eventos_tipo_fecha on public.eventos (tipo, fecha);
