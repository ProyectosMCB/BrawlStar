-- ALBUM BRAWL - Script 7: paquetes, lotes de sobres, sobres guardados, misiones, racha y logros
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 5)
-- No borra tablas ni datos. Solo agrega columnas/tablas nuevas y reemplaza funciones.

begin;

-- 1. COLUMNAS NUEVAS EN JUGADORES ------------------------------------------
alter table public.jugadores
  add column if not exists sobres_extra int  not null default 0 check (sobres_extra >= 0),  -- sobres guardados (premios)
  add column if not exists racha        int  not null default 0,
  add column if not exists racha_max    int  not null default 0,
  add column if not exists racha_dia    date,                                              -- ultimo dia reclamado
  add column if not exists protectores  int  not null default 0 check (protectores >= 0);

-- 2. CONFIGURACION (todo editable sin tocar codigo) --------------------------
insert into public.configuracion (clave, valor) values
  ('precio_sobre', '{"monedas":300}'),
  ('lotes_sobre',  '[{"n":5,"monedas":1350},{"n":10,"monedas":2550}]'),
  ('paquetes', '[
     {"id":"p10",  "creditos":10,  "monedas":50,   "sobres":0},
     {"id":"p25",  "creditos":25,  "monedas":140,  "sobres":0},
     {"id":"p50",  "creditos":50,  "monedas":300,  "sobres":1},
     {"id":"p100", "creditos":100, "monedas":650,  "sobres":2},
     {"id":"p200", "creditos":200, "monedas":1400, "sobres":3}]'),
  -- valores de las cartas de recurso de cada sobre (los creditos son mas escasos que las monedas)
  ('recurso_creditos', '{"valores":[1,2,3,5,10,25],"pesos":[55,25,12,5,2.5,0.5]}'),
  ('recurso_monedas',  '{"valores":[10,20,30,50,100,200],"pesos":[55,25,12,5,2.5,0.5]}'),
  -- premio de cada dia de la racha (se repite cada 7 dias)
  ('racha_premios', '[
     {"monedas":30},{"monedas":50},{"monedas":80,"creditos":1},{"monedas":100},
     {"monedas":150,"creditos":2},{"monedas":200},{"sobres":1,"creditos":5}]'),
  ('precio_protector', '{"monedas":500,"maximo":3}')
on conflict (clave) do update set valor = excluded.valor;
delete from public.configuracion where clave = 'cambio_creditos';

-- 3. PROGRESO, MISIONES Y LOGROS (tablas) ------------------------------------
-- Contadores de por vida (sobre_abierto, intercambio, carta_vendida, ...)
create table if not exists public.progreso (
  jugador_id uuid not null references public.jugadores(id) on delete cascade,
  clave      text not null,
  valor      int  not null default 0,
  primary key (jugador_id, clave)
);

-- Catalogo de misiones. "evento" es lo que hay que hacer; "meta" cuantas veces.
create table if not exists public.misiones_def (
  clave   text primary key,
  tipo    text not null check (tipo in ('diaria', 'semanal')),
  titulo  text not null,
  evento  text not null,
  meta    int  not null check (meta > 0),
  premio  jsonb not null,            -- {"monedas":50,"creditos":2,"sobres":1}
  activa  boolean not null default true
);

create table if not exists public.misiones_jugador (
  id         bigint generated always as identity primary key,
  jugador_id uuid not null references public.jugadores(id) on delete cascade,
  tipo       text not null,
  periodo    date not null,          -- dia (diarias) o lunes de la semana (semanales), hora de Lima
  mision     text not null references public.misiones_def(clave),
  progreso   int  not null default 0,
  reclamada  boolean not null default false,
  unique (jugador_id, periodo, mision)
);

create table if not exists public.logros_def (
  clave       text primary key,
  titulo      text not null,
  descripcion text not null,
  emoji       text not null default '🏆',
  contador    text not null,         -- ver funcion contador_logro
  meta        int  not null check (meta > 0),
  premio      jsonb not null,
  orden       int  not null default 0
);

create table if not exists public.logros_jugador (
  jugador_id  uuid not null references public.jugadores(id) on delete cascade,
  clave       text not null references public.logros_def(clave),
  reclamado_en timestamptz not null default now(),
  primary key (jugador_id, clave)
);

alter table public.progreso         enable row level security;
alter table public.misiones_def     enable row level security;
alter table public.misiones_jugador enable row level security;
alter table public.logros_def       enable row level security;
alter table public.logros_jugador   enable row level security;

-- Misiones iniciales
insert into public.misiones_def (clave, tipo, titulo, evento, meta, premio) values
  ('d_sobre1',   'diaria',  'Abre 1 sobre',                    'sobre_abierto',   1, '{"monedas":40}'),
  ('d_sobre3',   'diaria',  'Abre 3 sobres',                   'sobre_abierto',   3, '{"monedas":100,"creditos":1}'),
  ('d_pegar1',   'diaria',  'Pega 1 carta en el álbum',        'carta_pegada',    1, '{"monedas":30}'),
  ('d_pegar3',   'diaria',  'Pega 3 cartas en el álbum',       'carta_pegada',    3, '{"monedas":80,"creditos":1}'),
  ('d_vender2',  'diaria',  'Vende 2 repetidas',               'carta_vendida',   2, '{"monedas":50}'),
  ('d_comprar1', 'diaria',  'Compra 1 carta en la tienda',     'carta_comprada',  1, '{"monedas":60,"creditos":1}'),
  ('d_trueque1', 'diaria',  'Haz 1 intercambio con un amigo',  'intercambio',     1, '{"monedas":80,"creditos":2}'),
  ('d_amigo1',   'diaria',  'Agrega a 1 amigo',                'amigo_agregado',  1, '{"creditos":3}'),
  ('d_racha',    'diaria',  'Reclama tu racha de hoy',         'racha_reclamada', 1, '{"monedas":25}'),
  ('s_sobre15',  'semanal', 'Abre 15 sobres',                  'sobre_abierto',  15, '{"creditos":10,"monedas":200}'),
  ('s_pegar20',  'semanal', 'Pega 20 cartas en el álbum',      'carta_pegada',   20, '{"creditos":8,"sobres":1}'),
  ('s_trueque3', 'semanal', 'Haz 3 intercambios',              'intercambio',     3, '{"creditos":10}'),
  ('s_vender10', 'semanal', 'Vende 10 repetidas',              'carta_vendida',  10, '{"monedas":300,"creditos":3}'),
  ('s_racha5',   'semanal', 'Reclama la racha 5 días',         'racha_reclamada', 5, '{"creditos":6,"sobres":1}'),
  ('s_comprar5', 'semanal', 'Compra 5 cartas en la tienda',    'carta_comprada',  5, '{"creditos":6,"monedas":150}'),
  ('s_misiones', 'semanal', 'Reclama 10 misiones',             'mision_reclamada',10, '{"creditos":8,"monedas":200}')
on conflict (clave) do nothing;

-- Logros iniciales
insert into public.logros_def (clave, titulo, descripcion, emoji, contador, meta, premio, orden) values
  ('sobres_1',    'Primer sobre',         'Abre tu primer sobre',               '📦', 'sobre_abierto',   1,  '{"creditos":2}', 10),
  ('sobres_25',   'Abridor',              'Abre 25 sobres',                     '📦', 'sobre_abierto',   25, '{"creditos":6,"monedas":200}', 11),
  ('sobres_100',  'Mil sobres... casi',   'Abre 100 sobres',                    '🎁', 'sobre_abierto',   100,'{"creditos":20,"sobres":2}', 12),
  ('pegadas_10',  'Coleccionista I',      'Pega 10 cartas en el álbum',         '📖', 'pegadas',         10, '{"creditos":3}', 20),
  ('pegadas_30',  'Coleccionista II',     'Pega 30 cartas en el álbum',         '📖', 'pegadas',         30, '{"creditos":8,"monedas":300}', 21),
  ('pegadas_60',  'Coleccionista III',    'Pega 60 cartas en el álbum',         '📖', 'pegadas',         60, '{"creditos":15,"sobres":1}', 22),
  ('pegadas_112', 'Álbum completo',       'Pega las 112 cartas',                '👑', 'pegadas',         112,'{"creditos":60,"sobres":3}', 23),
  ('hojas_1',     'Primera hoja',         'Completa una hoja del álbum',        '📄', 'hojas',           1,  '{"creditos":5}', 30),
  ('hojas_5',     'Cinco hojas',          'Completa 5 hojas',                   '📄', 'hojas',           5,  '{"creditos":15,"sobres":1}', 31),
  ('ultra_1',     'Carta Ultra',          'Consigue una carta Ultra o Limitada','🌟', 'ultras',          1,  '{"creditos":10}', 40),
  ('trueque_1',   'Primer trato',         'Haz tu primer intercambio',          '🔁', 'intercambio',     1,  '{"creditos":3}', 50),
  ('trueque_10',  'Comerciante',          'Haz 10 intercambios',                '🔁', 'intercambio',     10, '{"creditos":10,"sobres":1}', 51),
  ('amigos_1',    'Nunca solo',           'Ten 1 amigo',                        '🤝', 'amigos',          1,  '{"creditos":3}', 60),
  ('amigos_5',    'Popular',              'Ten 5 amigos',                       '🤝', 'amigos',          5,  '{"creditos":8}', 61),
  ('racha_7',     'Una semana seguida',   'Llega a una racha de 7 días',        '🔥', 'racha_max',       7,  '{"creditos":8}', 70),
  ('racha_30',    'Imparable',            'Llega a una racha de 30 días',       '🔥', 'racha_max',       30, '{"creditos":30,"sobres":2}', 71),
  ('ventas_20',   'Vendedor',             'Vende 20 cartas repetidas',          '💰', 'carta_vendida',   20, '{"creditos":5}', 80),
  ('tienda_10',   'Cliente frecuente',    'Compra 10 cartas en la tienda',      '🛒', 'carta_comprada',  10, '{"creditos":5}', 81)
on conflict (clave) do nothing;

-- 4. FUNCIONES INTERNAS (no se pueden llamar desde la pagina) -----------------
create or replace function public.hoy_lima()
returns date language sql stable set search_path = '' as $$
  select (now() at time zone 'America/Lima')::date;
$$;

-- Reparte 3 misiones diarias y 3 semanales si aun no tiene las de hoy / esta semana
create or replace function public.asegurar_misiones(uid uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  hoy date := public.hoy_lima();
  sem date := date_trunc('week', public.hoy_lima()::timestamp)::date;
begin
  if not exists (select 1 from public.misiones_jugador where jugador_id = uid and periodo = hoy and tipo = 'diaria') then
    insert into public.misiones_jugador (jugador_id, tipo, periodo, mision)
    select uid, 'diaria', hoy, clave from public.misiones_def
     where tipo = 'diaria' and activa order by random() limit 3
    on conflict do nothing;
  end if;
  if not exists (select 1 from public.misiones_jugador where jugador_id = uid and periodo = sem and tipo = 'semanal') then
    insert into public.misiones_jugador (jugador_id, tipo, periodo, mision)
    select uid, 'semanal', sem, clave from public.misiones_def
     where tipo = 'semanal' and activa order by random() limit 3
    on conflict do nothing;
  end if;
  delete from public.misiones_jugador where jugador_id = uid and periodo < hoy - 30;
end;
$$;

-- Anota que el jugador hizo algo (suma al contador de por vida y a sus misiones activas)
create or replace function public.registrar_evento(uid uuid, p_evento text, n int default 1)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  hoy date := public.hoy_lima();
  sem date := date_trunc('week', public.hoy_lima()::timestamp)::date;
begin
  insert into public.progreso (jugador_id, clave, valor) values (uid, p_evento, n)
  on conflict (jugador_id, clave) do update set valor = public.progreso.valor + n;

  perform public.asegurar_misiones(uid);

  update public.misiones_jugador m
     set progreso = least(m.progreso + n, d.meta)
    from public.misiones_def d
   where m.jugador_id = uid and m.mision = d.clave and d.evento = p_evento
     and not m.reclamada
     and m.periodo = case when d.tipo = 'diaria' then hoy else sem end;
end;
$$;

-- Da un premio {"creditos":n,"monedas":n,"sobres":n}
create or replace function public.premiar(uid uuid, premio jsonb)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.jugadores set
    creditos     = creditos     + coalesce((premio ->> 'creditos')::int, 0),
    monedas      = monedas      + coalesce((premio ->> 'monedas')::int, 0),
    sobres_extra = sobres_extra + coalesce((premio ->> 'sobres')::int, 0)
  where id = uid;
$$;

-- Valor al azar de una carta de recurso. p_clave: 'recurso_creditos' | 'recurso_monedas'
create or replace function public.elegir_recurso(p_clave text)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  cfg  jsonb;
  tot  numeric;
  roll numeric;
  acc  numeric := 0;
  i    int;
  n    int;
begin
  select valor into cfg from public.configuracion where clave = p_clave;
  select sum(x::numeric) into tot from jsonb_array_elements_text(cfg -> 'pesos') x;
  n := jsonb_array_length(cfg -> 'valores');
  roll := random() * tot;
  for i in 0 .. n - 1 loop
    acc := acc + (cfg -> 'pesos' ->> i)::numeric;
    if roll < acc then
      return (cfg -> 'valores' ->> i)::int;
    end if;
  end loop;
  return (cfg -> 'valores' ->> (n - 1))::int;
end;
$$;

-- Abre n sobres de golpe (2 cartas + 1 recurso de creditos + 1 de monedas cada uno)
create or replace function public.abrir_n(uid uuid, n int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  salida   jsonb := '[]'::jsonb;
  rz       text;
  cid      int;
  es_nueva boolean;
  c        public.cartas%rowtype;
  i        int;
  k        int;
  v_cred   int := 0;
  v_mon    int := 0;
begin
  for i in 1 .. n loop
    for k in 1 .. 2 loop
      rz := public.elegir_rareza();
      select id into cid from public.cartas where rareza = rz and activa order by random() limit 1;

      insert into public.inventario (jugador_id, carta_id, cantidad)
      values (uid, cid, 1)
      on conflict (jugador_id, carta_id)
      do update set cantidad = public.inventario.cantidad + 1
      returning (cantidad = 1) into es_nueva;

      select * into c from public.cartas where id = cid;
      salida := salida || jsonb_build_array(jsonb_build_object(
        'id', c.id, 'nombre', c.nombre, 'rareza', c.rareza, 'archivo', c.archivo, 'nueva', es_nueva));
    end loop;
    v_cred := v_cred + public.elegir_recurso('recurso_creditos');
    v_mon  := v_mon  + public.elegir_recurso('recurso_monedas');
  end loop;

  update public.jugadores set creditos = creditos + v_cred, monedas = monedas + v_mon where id = uid;
  perform public.registrar_evento(uid, 'sobre_abierto', n);

  return jsonb_build_object('cartas', salida, 'creditos', v_cred, 'monedas', v_mon);
end;
$$;

-- Valor actual de lo que mide un logro
create or replace function public.contador_logro(uid uuid, p_contador text)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  v int;
begin
  if p_contador = 'pegadas' then
    select count(*) into v from public.inventario where jugador_id = uid and pegada;
  elsif p_contador = 'hojas' then
    -- hoja 0: carta 1 | hojas 1..12: de 9 cartas (2-109) | hoja 13: cartas 110-112
    select count(*) into v from (
      select pg from (
        select case when carta_id = 1 then 0 when carta_id <= 109 then (carta_id - 2) / 9 + 1 else 13 end as pg
        from public.inventario where jugador_id = uid and pegada
      ) x group by pg
      having count(*) = case when pg = 0 then 1 when pg = 13 then 3 else 9 end
    ) y;
  elsif p_contador = 'ultras' then
    select count(*) into v from public.inventario i join public.cartas c on c.id = i.carta_id
     where i.jugador_id = uid and i.cantidad > 0 and c.rareza in ('ultra', 'limitada');
  elsif p_contador = 'amigos' then
    select count(*) into v from public.amistades where estado = 'aceptada' and (de = uid or para = uid);
  elsif p_contador = 'racha_max' then
    select racha_max into v from public.jugadores where id = uid;
  else
    select valor into v from public.progreso where jugador_id = uid and clave = p_contador;
  end if;
  return coalesce(v, 0);
end;
$$;

-- 5. FUNCIONES EXISTENTES QUE AHORA ANOTAN EVENTOS -----------------------------
create or replace function public.pegar_carta(p_carta int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.inventario set pegada = true
   where jugador_id = auth.uid() and carta_id = p_carta and cantidad > 0 and not pegada;
  if not found then
    raise exception 'No puedes pegar esa carta';
  end if;
  perform public.registrar_evento(auth.uid(), 'carta_pegada', 1);
end;
$$;

-- Abrir sobre. p_pago: 'gratis' | 'monedas' | 'guardado' (los que ganaste de premio)
create or replace function public.abrir_sobre(p_pago text default 'gratis')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid        uuid := auth.uid();
  j          public.jugadores%rowtype;
  hoy        date := public.hoy_lima();
  precio     int;
  gratis_max int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into j from public.jugadores where id = uid for update;
  if not found then
    raise exception 'Jugador no encontrado';
  end if;

  select (valor #>> '{}')::int into gratis_max from public.configuracion where clave = 'sobres_gratis_dia';
  select (valor ->> 'monedas')::int into precio from public.configuracion where clave = 'precio_sobre';

  if p_pago = 'gratis' then
    if j.dia_sobres is distinct from hoy then
      j.sobres_usados := 0;
    end if;
    if j.sobres_usados >= gratis_max then
      raise exception 'Ya abriste tus sobres gratis de hoy';
    end if;
    update public.jugadores set dia_sobres = hoy, sobres_usados = j.sobres_usados + 1 where id = uid;

  elsif p_pago = 'monedas' then
    if j.monedas < precio then
      raise exception 'No tienes suficientes monedas';
    end if;
    update public.jugadores set monedas = monedas - precio where id = uid;

  elsif p_pago = 'guardado' then
    if j.sobres_extra < 1 then
      raise exception 'No tienes sobres guardados';
    end if;
    update public.jugadores set sobres_extra = sobres_extra - 1 where id = uid;

  else
    raise exception 'Forma de pago no valida';
  end if;

  return public.abrir_n(uid, 1);
end;
$$;

create or replace function public.comprar_carta(p_slot int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid      uuid := auth.uid();
  h        timestamptz := date_trunc('hour', now());
  j        public.jugadores%rowtype;
  t        public.tienda_jugador%rowtype;
  c        public.cartas%rowtype;
  precio   int;
  es_nueva boolean;
  s_cred   int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into j from public.jugadores where id = uid for update;
  if not found then
    raise exception 'Jugador no encontrado';
  end if;

  select * into t from public.tienda_jugador where jugador_id = uid and hora = h and slot = p_slot;
  if not found or t.carta_id is null then
    raise exception 'Esa carta no esta disponible';
  end if;
  if t.comprada then
    raise exception 'Ya compraste esa carta en esta hora';
  end if;

  select * into c from public.cartas where id = t.carta_id;
  select (valor ->> c.rareza)::int into precio from public.configuracion where clave = 'precio_tienda';
  if precio is null then
    raise exception 'Esta carta no tiene precio';
  end if;
  if j.creditos < precio then
    raise exception 'No tienes suficientes creditos';
  end if;

  update public.jugadores set creditos = creditos - precio where id = uid returning creditos into s_cred;
  update public.tienda_jugador set comprada = true
   where jugador_id = uid and hora = h and slot = p_slot;

  insert into public.inventario (jugador_id, carta_id, cantidad)
  values (uid, c.id, 1)
  on conflict (jugador_id, carta_id)
  do update set cantidad = public.inventario.cantidad + 1
  returning (cantidad = 1) into es_nueva;

  perform public.registrar_evento(uid, 'carta_comprada', 1);

  return jsonb_build_object(
    'carta', jsonb_build_object('id', c.id, 'nombre', c.nombre, 'rareza', c.rareza,
                                'archivo', c.archivo, 'nueva', es_nueva),
    'precio', precio,
    'saldo_creditos', s_cred);
end;
$$;

create or replace function public.vender_carta(p_carta int, p_cantidad int default 1)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid     uuid := auth.uid();
  inv     public.inventario%rowtype;
  rz      text;
  precio  int;
  s_mon   int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_cantidad is null or p_cantidad < 1 then
    raise exception 'Cantidad no valida';
  end if;

  perform 1 from public.jugadores where id = uid for update;

  select * into inv from public.inventario where jugador_id = uid and carta_id = p_carta;
  if not found or inv.cantidad - 1 < p_cantidad then
    raise exception 'Solo puedes vender cartas repetidas';
  end if;

  select rareza into rz from public.cartas where id = p_carta;
  select (valor ->> rz)::int into precio from public.configuracion where clave = 'precio_venta';
  if precio is null then
    raise exception 'Esta carta no se puede vender';
  end if;

  update public.inventario set cantidad = cantidad - p_cantidad
   where jugador_id = uid and carta_id = p_carta;
  update public.jugadores set monedas = monedas + precio * p_cantidad
   where id = uid returning monedas into s_mon;

  perform public.registrar_evento(uid, 'carta_vendida', p_cantidad);

  return jsonb_build_object('ganado', precio * p_cantidad, 'saldo_monedas', s_mon);
end;
$$;

create or replace function public.responder_solicitud(p_id bigint, p_aceptar boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  a   public.amistades%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_aceptar then
    update public.amistades set estado = 'aceptada'
     where id = p_id and para = uid and estado = 'pendiente'
    returning * into a;
    if found then
      perform public.registrar_evento(a.de, 'amigo_agregado', 1);
      perform public.registrar_evento(a.para, 'amigo_agregado', 1);
    end if;
  else
    delete from public.amistades where id = p_id and para = uid and estado = 'pendiente';
  end if;
  if not found then
    raise exception 'Solicitud no encontrada';
  end if;
end;
$$;

create or replace function public.enviar_solicitud(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid  uuid := auth.uid();
  otro public.jugadores%rowtype;
  a    public.amistades%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into otro from public.jugadores where codigo = upper(trim(p_codigo));
  if not found then
    raise exception 'No existe ningun jugador con ese ID';
  end if;
  if otro.id = uid then
    raise exception 'Ese es tu propio ID';
  end if;

  select * into a from public.amistades
   where (de = uid and para = otro.id) or (de = otro.id and para = uid);

  if found then
    if a.estado = 'aceptada' then
      raise exception 'Ya son amigos';
    elsif a.de = uid then
      raise exception 'Ya le enviaste una solicitud';
    else
      update public.amistades set estado = 'aceptada' where id = a.id;
      perform public.registrar_evento(uid, 'amigo_agregado', 1);
      perform public.registrar_evento(otro.id, 'amigo_agregado', 1);
      return jsonb_build_object('estado', 'aceptada', 'nombre', otro.nombre);
    end if;
  end if;

  if (select count(*) from public.amistades where de = uid and estado = 'pendiente') >= 20 then
    raise exception 'Tienes demasiadas solicitudes pendientes';
  end if;

  insert into public.amistades (de, para) values (uid, otro.id);
  return jsonb_build_object('estado', 'pendiente', 'nombre', otro.nombre);
end;
$$;

create or replace function public.responder_intercambio(p_id bigint, p_aceptar boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid      uuid := auth.uid();
  t        public.intercambios%rowtype;
  c        public.cartas%rowtype;
  es_nueva boolean;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into t from public.intercambios where id = p_id for update;
  if not found or t.para <> uid then
    raise exception 'Intercambio no encontrado';
  end if;
  if t.estado <> 'pendiente' then
    raise exception 'Este intercambio ya no esta disponible';
  end if;

  if not p_aceptar then
    update public.intercambios set estado = 'rechazado', resuelto_en = now() where id = t.id;
    return jsonb_build_object('estado', 'rechazado');
  end if;

  perform 1 from public.jugadores where id in (t.de, t.para) order by id for update;

  if not public.son_amigos(t.de, t.para) then
    raise exception 'Ya no son amigos';
  end if;
  if not exists (select 1 from public.inventario
                  where jugador_id = t.de and carta_id = t.ofrece and cantidad > 1) then
    raise exception 'Quien propuso ya no tiene esa carta repetida';
  end if;
  if not exists (select 1 from public.inventario
                  where jugador_id = t.para and carta_id = t.pide and cantidad > 1) then
    raise exception 'Ya no tienes esa carta repetida';
  end if;

  update public.inventario set cantidad = cantidad - 1 where jugador_id = t.de   and carta_id = t.ofrece;
  update public.inventario set cantidad = cantidad - 1 where jugador_id = t.para and carta_id = t.pide;

  insert into public.inventario (jugador_id, carta_id, cantidad) values (t.de, t.pide, 1)
  on conflict (jugador_id, carta_id) do update set cantidad = public.inventario.cantidad + 1;

  insert into public.inventario (jugador_id, carta_id, cantidad) values (t.para, t.ofrece, 1)
  on conflict (jugador_id, carta_id) do update set cantidad = public.inventario.cantidad + 1
  returning (cantidad = 1) into es_nueva;

  update public.intercambios set estado = 'aceptado', resuelto_en = now() where id = t.id;
  perform public.registrar_evento(t.de, 'intercambio', 1);
  perform public.registrar_evento(t.para, 'intercambio', 1);

  select * into c from public.cartas where id = t.ofrece;
  return jsonb_build_object(
    'estado', 'aceptado',
    'carta', jsonb_build_object('id', c.id, 'nombre', c.nombre, 'rareza', c.rareza,
                                'archivo', c.archivo, 'nueva', es_nueva));
end;
$$;

-- 6. COMPRAS NUEVAS: lotes de sobres, paquetes y protector de racha ---------------
drop function if exists public.cambiar_creditos(int);

-- Lote de 5 o 10 sobres (pagado con monedas, con descuento). Se abren de golpe.
create or replace function public.comprar_lote(p_n int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid    uuid := auth.uid();
  j      public.jugadores%rowtype;
  lote   jsonb;
  precio int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into j from public.jugadores where id = uid for update;

  select x into lote from public.configuracion c, jsonb_array_elements(c.valor) x
   where c.clave = 'lotes_sobre' and (x ->> 'n')::int = p_n;
  if lote is null then
    raise exception 'Ese lote no existe';
  end if;
  precio := (lote ->> 'monedas')::int;
  if j.monedas < precio then
    raise exception 'No tienes suficientes monedas';
  end if;

  update public.jugadores set monedas = monedas - precio where id = uid;
  return public.abrir_n(uid, p_n);
end;
$$;

-- Paquete: pagas creditos y recibes monedas (+ a veces sobres, que se abren al instante)
create or replace function public.comprar_paquete(p_id text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid  uuid := auth.uid();
  j    public.jugadores%rowtype;
  p    jsonb;
  res  jsonb;
  n    int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into j from public.jugadores where id = uid for update;

  select x into p from public.configuracion c, jsonb_array_elements(c.valor) x
   where c.clave = 'paquetes' and x ->> 'id' = p_id;
  if p is null then
    raise exception 'Ese paquete no existe';
  end if;
  if j.creditos < (p ->> 'creditos')::int then
    raise exception 'No tienes suficientes creditos';
  end if;

  update public.jugadores
     set creditos = creditos - (p ->> 'creditos')::int, monedas = monedas + (p ->> 'monedas')::int
   where id = uid;
  perform public.registrar_evento(uid, 'paquete_comprado', 1);

  n := coalesce((p ->> 'sobres')::int, 0);
  if n > 0 then
    res := public.abrir_n(uid, n);
  else
    res := jsonb_build_object('cartas', '[]'::jsonb, 'creditos', 0, 'monedas', 0);
  end if;
  return res || jsonb_build_object('monedas_paquete', (p ->> 'monedas')::int);
end;
$$;

-- Protector de racha: salva la racha si faltas exactamente 1 dia
create or replace function public.comprar_protector()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid    uuid := auth.uid();
  j      public.jugadores%rowtype;
  cfg    jsonb;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into j from public.jugadores where id = uid for update;
  select valor into cfg from public.configuracion where clave = 'precio_protector';
  if j.protectores >= (cfg ->> 'maximo')::int then
    raise exception 'Ya tienes el maximo de protectores';
  end if;
  if j.monedas < (cfg ->> 'monedas')::int then
    raise exception 'No tienes suficientes monedas';
  end if;
  update public.jugadores set monedas = monedas - (cfg ->> 'monedas')::int, protectores = protectores + 1
   where id = uid;
  return jsonb_build_object('protectores', j.protectores + 1);
end;
$$;

-- 7. MISIONES -------------------------------------------------------------------
create or replace function public.ver_misiones()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  hoy date := public.hoy_lima();
  sem date := date_trunc('week', public.hoy_lima()::timestamp)::date;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  perform 1 from public.jugadores where id = uid for update;
  perform public.asegurar_misiones(uid);

  return jsonb_build_object(
    'diarias', coalesce((
      select jsonb_agg(jsonb_build_object('id', m.id, 'titulo', d.titulo, 'progreso', m.progreso,
               'meta', d.meta, 'premio', d.premio, 'reclamada', m.reclamada) order by m.id)
      from public.misiones_jugador m join public.misiones_def d on d.clave = m.mision
      where m.jugador_id = uid and m.tipo = 'diaria' and m.periodo = hoy), '[]'::jsonb),
    'semanales', coalesce((
      select jsonb_agg(jsonb_build_object('id', m.id, 'titulo', d.titulo, 'progreso', m.progreso,
               'meta', d.meta, 'premio', d.premio, 'reclamada', m.reclamada) order by m.id)
      from public.misiones_jugador m join public.misiones_def d on d.clave = m.mision
      where m.jugador_id = uid and m.tipo = 'semanal' and m.periodo = sem), '[]'::jsonb),
    'reinicia_diaria',  ((hoy + 1)::timestamp at time zone 'America/Lima'),
    'reinicia_semanal', ((sem + 7)::timestamp at time zone 'America/Lima'));
end;
$$;

create or replace function public.reclamar_mision(p_id bigint)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  hoy date := public.hoy_lima();
  sem date := date_trunc('week', public.hoy_lima()::timestamp)::date;
  m   public.misiones_jugador%rowtype;
  d   public.misiones_def%rowtype;
  vigente date;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  perform 1 from public.jugadores where id = uid for update;

  select * into m from public.misiones_jugador where id = p_id and jugador_id = uid for update;
  if not found then
    raise exception 'Mision no encontrada';
  end if;
  select * into d from public.misiones_def where clave = m.mision;

  if m.tipo = 'diaria' then vigente := hoy; else vigente := sem; end if;
  if m.periodo <> vigente then
    raise exception 'Esta mision ya vencio';
  end if;
  if m.reclamada then
    raise exception 'Ya reclamaste esta mision';
  end if;
  if m.progreso < d.meta then
    raise exception 'Aun no completas esta mision';
  end if;

  update public.misiones_jugador set reclamada = true where id = m.id;
  perform public.premiar(uid, d.premio);
  perform public.registrar_evento(uid, 'mision_reclamada', 1);
  return d.premio;
end;
$$;

-- 8. RACHA -----------------------------------------------------------------------
create or replace function public.ver_racha()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid    uuid := auth.uid();
  hoy    date := public.hoy_lima();
  j      public.jugadores%rowtype;
  actual int;
  hecho  boolean;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into j from public.jugadores where id = uid;

  hecho := coalesce(j.racha_dia = hoy, false);
  if j.racha_dia is null then
    actual := 0;
  elsif j.racha_dia >= hoy - 1 then
    actual := j.racha;
  elsif j.racha_dia = hoy - 2 and j.protectores > 0 then
    actual := j.racha;                      -- se salva con un protector
  else
    actual := 0;
  end if;

  return jsonb_build_object(
    'racha', actual,
    'maxima', j.racha_max,
    'reclamado_hoy', hecho,
    'dia_siguiente', (actual % 7) + 1,      -- dia del ciclo (1..7) que da la proxima vez que reclames
    'usara_protector', (not hecho) and j.racha_dia = hoy - 2 and j.protectores > 0,
    'protectores', j.protectores,
    'premios', (select valor from public.configuracion where clave = 'racha_premios'),
    'reinicia', ((hoy + 1)::timestamp at time zone 'America/Lima'));
end;
$$;

create or replace function public.reclamar_racha()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid    uuid := auth.uid();
  hoy    date := public.hoy_lima();
  j      public.jugadores%rowtype;
  nueva  int;
  premio jsonb;
  usa_p  boolean := false;
  premios jsonb;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into j from public.jugadores where id = uid for update;

  if j.racha_dia = hoy then
    raise exception 'Ya reclamaste la racha de hoy';
  end if;

  if j.racha_dia is not null and j.racha_dia = hoy - 1 then
    nueva := j.racha + 1;
  elsif j.racha_dia is not null and j.racha_dia = hoy - 2 and j.protectores > 0 then
    nueva := j.racha + 1;
    usa_p := true;
  else
    nueva := 1;
  end if;

  select valor into premios from public.configuracion where clave = 'racha_premios';
  premio := premios -> ((nueva - 1) % jsonb_array_length(premios));

  update public.jugadores
     set racha = nueva, racha_dia = hoy, racha_max = greatest(racha_max, nueva),
         protectores = protectores - case when usa_p then 1 else 0 end
   where id = uid;
  perform public.premiar(uid, premio);
  perform public.registrar_evento(uid, 'racha_reclamada', 1);

  return jsonb_build_object('racha', nueva, 'premio', premio, 'uso_protector', usa_p);
end;
$$;

-- 9. LOGROS Y ESTADISTICAS -----------------------------------------------------------
create or replace function public.ver_logros()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  j   public.jugadores%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into j from public.jugadores where id = uid;

  return jsonb_build_object(
    'logros', coalesce((
      select jsonb_agg(jsonb_build_object(
               'clave', d.clave, 'titulo', d.titulo, 'descripcion', d.descripcion, 'emoji', d.emoji,
               'progreso', public.contador_logro(uid, d.contador), 'meta', d.meta, 'premio', d.premio,
               'reclamado', exists (select 1 from public.logros_jugador l where l.jugador_id = uid and l.clave = d.clave))
             order by d.orden)
      from public.logros_def d), '[]'::jsonb),
    'stats', jsonb_build_object(
      'pegadas',     public.contador_logro(uid, 'pegadas'),
      'distintas',   (select count(*) from public.inventario where jugador_id = uid and cantidad > 0),
      'total',       (select coalesce(sum(cantidad), 0) from public.inventario where jugador_id = uid),
      'repetidas',   (select coalesce(sum(cantidad - 1), 0) from public.inventario where jugador_id = uid and cantidad > 1),
      'hojas',       public.contador_logro(uid, 'hojas'),
      'sobres',      public.contador_logro(uid, 'sobre_abierto'),
      'intercambios',public.contador_logro(uid, 'intercambio'),
      'amigos',      public.contador_logro(uid, 'amigos'),
      'racha_max',   j.racha_max,
      'desde',       j.creado_en));
end;
$$;

create or replace function public.reclamar_logro(p_clave text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  d   public.logros_def%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  perform 1 from public.jugadores where id = uid for update;

  select * into d from public.logros_def where clave = p_clave;
  if not found then
    raise exception 'Logro no encontrado';
  end if;
  if exists (select 1 from public.logros_jugador where jugador_id = uid and clave = p_clave) then
    raise exception 'Ya reclamaste este logro';
  end if;
  if public.contador_logro(uid, d.contador) < d.meta then
    raise exception 'Aun no cumples este logro';
  end if;

  insert into public.logros_jugador (jugador_id, clave) values (uid, p_clave);
  perform public.premiar(uid, d.premio);
  return d.premio;
end;
$$;

-- 10. PERMISOS --------------------------------------------------------------------------
revoke execute on function public.hoy_lima()                         from public, anon, authenticated;
revoke execute on function public.asegurar_misiones(uuid)            from public, anon, authenticated;
revoke execute on function public.registrar_evento(uuid, text, int)  from public, anon, authenticated;
revoke execute on function public.premiar(uuid, jsonb)               from public, anon, authenticated;
revoke execute on function public.elegir_recurso(text)               from public, anon, authenticated;
revoke execute on function public.abrir_n(uuid, int)                 from public, anon, authenticated;
revoke execute on function public.contador_logro(uuid, text)         from public, anon, authenticated;

revoke execute on function public.comprar_lote(int)       from public, anon;
revoke execute on function public.comprar_paquete(text)   from public, anon;
revoke execute on function public.comprar_protector()     from public, anon;
revoke execute on function public.ver_misiones()          from public, anon;
revoke execute on function public.reclamar_mision(bigint) from public, anon;
revoke execute on function public.ver_racha()             from public, anon;
revoke execute on function public.reclamar_racha()        from public, anon;
revoke execute on function public.ver_logros()            from public, anon;
revoke execute on function public.reclamar_logro(text)    from public, anon;

grant execute on function public.comprar_lote(int)       to authenticated;
grant execute on function public.comprar_paquete(text)   to authenticated;
grant execute on function public.comprar_protector()     to authenticated;
grant execute on function public.ver_misiones()          to authenticated;
grant execute on function public.reclamar_mision(bigint) to authenticated;
grant execute on function public.ver_racha()             to authenticated;
grant execute on function public.reclamar_racha()        to authenticated;
grant execute on function public.ver_logros()            to authenticated;
grant execute on function public.reclamar_logro(text)    to authenticated;

commit;

notify pgrst, 'reload schema';
