-- ALBUM BRAWL - Script 1: tablas, permisos, cuentas y cartas iniciales
-- Pegar completo en Supabase > SQL Editor > Run

-- 1. CATALOGO DE CARTAS ------------------------------------------------
create table public.cartas (
  id      int primary key,                 -- numero de la carta (1..112)
  rareza  text not null check (rareza in
          ('inicial','especial','superespecial','epico','mitico','legendario','ultra','limitada')),
  nombre  text not null,
  archivo text not null,                   -- nombre exacto del archivo en img/cartas/
  activa  boolean not null default true    -- false = todavia no sale en sobres ni tienda
);

-- 2. JUGADORES ----------------------------------------------------------
create table public.jugadores (
  id        uuid primary key references auth.users(id) on delete cascade,
  nombre    text not null check (char_length(nombre) between 1 and 20),
  codigo    text not null unique,          -- ID para que te agreguen como amigo
  creditos  int  not null default 100 check (creditos >= 0),
  gemas     int  not null default 20  check (gemas >= 0),
  creado_en timestamptz not null default now()
);

-- 3. INVENTARIO (cuantas copias de cada carta tiene cada jugador) ------
create table public.inventario (
  jugador_id uuid not null references public.jugadores(id) on delete cascade,
  carta_id   int  not null references public.cartas(id),
  cantidad   int  not null default 1 check (cantidad >= 0),
  pegada     boolean not null default false,   -- ya esta pegada en el album
  primary key (jugador_id, carta_id)
);

-- 4. CONFIGURACION (precios y probabilidades, editables sin tocar codigo)
create table public.configuracion (
  clave text primary key,
  valor jsonb not null
);

-- 5. SEGURIDAD (RLS) ----------------------------------------------------
alter table public.cartas        enable row level security;
alter table public.jugadores     enable row level security;
alter table public.inventario    enable row level security;
alter table public.configuracion enable row level security;

create policy "ver cartas" on public.cartas
  for select to anon, authenticated using (true);

create policy "ver configuracion" on public.configuracion
  for select to authenticated using (true);

create policy "ver mi perfil" on public.jugadores
  for select to authenticated using (id = (select auth.uid()));

create policy "cambiar mi nombre" on public.jugadores
  for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

create policy "ver mi inventario" on public.inventario
  for select to authenticated using (jugador_id = (select auth.uid()));

-- 6. PERMISOS (no se exponen tablas automaticamente, se da lo minimo) ---
grant select on public.cartas        to anon, authenticated;
grant select on public.configuracion to authenticated;
grant select on public.jugadores     to authenticated;
grant update (nombre) on public.jugadores to authenticated;   -- saldo NO se puede editar desde la pagina
grant select on public.inventario    to authenticated;        -- el inventario solo cambia via funciones

-- 7. CARTAS QUE YA TIENES (agrega las demas despues con otro INSERT) ----
-- 'archivo' debe ser IDENTICO al nombre del archivo (mayusculas incluidas)
insert into public.cartas (id, rareza, nombre, archivo) values
  (1,   'inicial',       'Shelly',         '1_IN_shelly.png'),
  (2,   'especial',      'Nita',           '2_EP_nita.png'),
  (3,   'especial',      'Colt',           '3_EP_colt.png'),
  (4,   'especial',      'Bull',           '4_EP_bull.png'),
  (5,   'especial',      'Brock',          '5_EP_brock.png'),
  (6,   'especial',      'El Primo',       '6_EP_elPrimo.png'),
  (7,   'especial',      'Barley',         '7_EP_barley.png'),
  (8,   'especial',      'Poco',           '8_EP_poco.png'),
  (9,   'especial',      'Rosa',           '9_EP_rosa.png'),
  (10,  'superespecial', 'Jessie',         '10_SE_jessie.png'),
  (11,  'superespecial', 'Dynamike',       '11_SE_dinamike.png'),
  (12,  'superespecial', 'Tick',           '12_SE_tick.png'),
  (13,  'superespecial', '8-Bit',          '13_SE_8-bit.png'),
  (14,  'superespecial', 'Rico',           '14_SE_rico.png'),
  (15,  'superespecial', 'Darryl',         '15_SE_darryl.png'),
  (16,  'superespecial', 'Penny',          '16_SE_penny.png'),
  (17,  'superespecial', 'Carl',           '17_SE_carl.png'),
  (18,  'superespecial', 'Jacky',          '18_SE_jacky.png'),
  (19,  'superespecial', 'Gus',            '19_SE_gus.png'),
  (110, 'ultra',         'Sirius',         '110_UT_sirius.png'),
  (111, 'ultra',         'Kaze',           '111_UT_kaze.png'),
  (112, 'limitada',      'Buzz Lightyear', '112_LM_buzzLightyear.png');

-- 8. CONFIGURACION INICIAL ----------------------------------------------
insert into public.configuracion (clave, valor) values
  ('probabilidades_sobre',
   '{"especial":36,"superespecial":27,"epico":21,"mitico":12,"legendario":3.5,"ultra":0.5}'),
  ('recurso_valores',   '{"valores":[10,20,30,50,100,200],"pesos":[55,25,12,5,2.5,0.5]}'),
  ('precio_tienda',
   '{"especial":40,"superespecial":80,"epico":150,"mitico":300,"legendario":600,"ultra":1200,"limitada":900}'),
  ('sobres_gratis_dia', '3'),
  ('precio_sobre',      '{"creditos":300,"gemas":60}');

-- 9. CREAR PERFIL AUTOMATICAMENTE AL REGISTRARSE -------------------------
create or replace function public.crear_jugador()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  c text;
begin
  loop
    c := upper(substr(md5(random()::text || clock_timestamp()::text), 1, 6));
    exit when not exists (select 1 from public.jugadores where codigo = c);
  end loop;

  insert into public.jugadores (id, nombre, codigo)
  values (new.id,
          left(coalesce(nullif(new.raw_user_meta_data->>'nombre', ''), 'Jugador'), 20),
          c);

  -- regalo inicial: Shelly
  insert into public.inventario (jugador_id, carta_id, cantidad) values (new.id, 1, 1);
  return new;
end;
$$;

revoke execute on function public.crear_jugador() from public, anon, authenticated;

create trigger al_crear_usuario
  after insert on auth.users
  for each row execute function public.crear_jugador();
