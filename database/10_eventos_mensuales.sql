-- ALBUM BRAWL - Script 10: evento del dia 30, album de 127 cartas (hojas 14 y 15)
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 8)
-- No borra tablas ni datos. Se puede ejecutar de nuevo sin romper nada.
--
-- Que hace:
--  * El album pasa a 127 cartas: hoja 14 = 110-112 + figuras de evento 113-118, hoja 15 = edicion especial 119-127.
--  * Cada dia 30 (hora de Lima; en febrero el ultimo dia del mes) hay un evento de 24 horas con 5 misiones
--    que se desbloquean una tras otra. Cada mision da premios y al final se reclama una figura exclusiva.
--  * La figura que se gana es la primera de la lista "evento_cartas" que el jugador aun no tiene.
--  * Modo PRUEBA al final del archivo, para probar el evento sin esperar al dia 30.

begin;

-- 1. CONFIGURACION (editable sin tocar codigo) ------------------------------------
insert into public.configuracion (clave, valor) values
  ('evento_dia',      '30'),
  ('evento_cartas',   '[113,114,115,116,117,118,119,120,121,122,123,124,125,126,127]'),
  -- premio que se da en lugar de la figura cuando el jugador ya tiene las 15
  ('evento_repetido', '{"creditos":20,"monedas":300}')
on conflict (clave) do nothing;

-- 2. TABLAS ---------------------------------------------------------------------------
create table if not exists public.evento_misiones_def (
  orden   int primary key check (orden between 1 and 20),
  titulo  text  not null,
  evento  text  not null,           -- lo que hay que hacer: sobre_abierto, carta_pegada, ... (ver registrar_evento)
  meta    int   not null check (meta > 0),
  premio  jsonb not null            -- {"monedas":150,"creditos":2,"sobres":1}
);

create table if not exists public.eventos_jugador (
  jugador_id       uuid not null references public.jugadores(id) on delete cascade,
  evento           text not null,   -- '2026-12' (mes del evento) o 'prueba'
  paso             int  not null default 0,   -- misiones ya reclamadas
  progreso         int  not null default 0,   -- avance de la mision actual
  figura_reclamada boolean not null default false,
  figura_carta     int references public.cartas(id),
  primary key (jugador_id, evento)
);

alter table public.evento_misiones_def enable row level security;
alter table public.eventos_jugador     enable row level security;

-- Las 5 misiones (sencillas, en este orden). Para cambiarlas: update en esta tabla.
insert into public.evento_misiones_def (orden, titulo, evento, meta, premio) values
  (1, 'Abre 1 sobre',                 'sobre_abierto', 1, '{"monedas":150}'),
  (2, 'Pega 1 carta en el álbum',     'carta_pegada',  1, '{"monedas":200,"creditos":3}'),
  (3, 'Abre 2 sobres',                'sobre_abierto', 2, '{"monedas":250,"sobres":1}'),
  (4, 'Pega 3 cartas en el álbum',    'carta_pegada',  3, '{"monedas":350,"creditos":6}'),
  (5, 'Abre 3 sobres',                'sobre_abierto', 3, '{"monedas":500,"creditos":15,"sobres":2}')
on conflict (orden) do nothing;

-- 3. FUNCIONES INTERNAS -------------------------------------------------------------------
-- Cual es el evento actual (o el proximo si hoy no hay): {id, inicio, fin, prueba}
create or replace function public.evento_calendario()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  cfg jsonb;
  ini timestamptz;
  fin timestamptz;
  dia int;
  mes date;
  ult date;
  d   date;
  i   int;
  hoy date := public.hoy_lima();
begin
  -- modo prueba: si existe la clave evento_prueba, ese evento manda mientras no termine
  select valor into cfg from public.configuracion where clave = 'evento_prueba';
  if cfg is not null and cfg ->> 'inicio' is not null then
    ini := (cfg ->> 'inicio')::timestamptz;
    fin := ini + make_interval(hours => coalesce((cfg ->> 'horas')::int, 24));
    if now() < fin then
      return jsonb_build_object('id', 'prueba', 'inicio', ini, 'fin', fin, 'prueba', true);
    end if;
  end if;

  select (valor #>> '{}')::int into dia from public.configuracion where clave = 'evento_dia';
  dia := coalesce(dia, 30);

  -- este mes y, si ya paso, el siguiente. En meses cortos (febrero) cae el ultimo dia del mes.
  for i in 0 .. 1 loop
    mes := (date_trunc('month', hoy::timestamp) + make_interval(months => i))::date;
    ult := (mes + interval '1 month')::date - 1;
    d   := mes + (least(dia, extract(day from ult)::int) - 1);
    ini := d::timestamp at time zone 'America/Lima';
    fin := (d + 1)::timestamp at time zone 'America/Lima';
    exit when now() < fin;
  end loop;

  return jsonb_build_object('id', to_char(d, 'YYYY-MM'), 'inicio', ini, 'fin', fin, 'prueba', false);
end;
$$;

-- Suma avance a la mision actual del evento (solo si el evento esta abierto y la mision coincide)
create or replace function public.evento_sumar(uid uuid, p_evento text, n int default 1)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  cal jsonb := public.evento_calendario();
  eid text  := cal ->> 'id';
  e   public.eventos_jugador%rowtype;
  d   public.evento_misiones_def%rowtype;
begin
  if now() < (cal ->> 'inicio')::timestamptz or now() >= (cal ->> 'fin')::timestamptz then
    return;
  end if;

  insert into public.eventos_jugador (jugador_id, evento) values (uid, eid) on conflict do nothing;
  select * into e from public.eventos_jugador where jugador_id = uid and evento = eid for update;

  select * into d from public.evento_misiones_def where orden = e.paso + 1;
  if not found or d.evento <> p_evento then
    return;
  end if;

  update public.eventos_jugador set progreso = least(progreso + n, d.meta)
   where jugador_id = uid and evento = eid;
end;
$$;

-- registrar_evento ahora tambien avisa al evento mensual (el resto queda igual que en el script 7)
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

  perform public.evento_sumar(uid, p_evento, n);
end;
$$;

-- 4. FUNCIONES PARA LA PAGINA ----------------------------------------------------------------
create or replace function public.ver_evento()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid     uuid := auth.uid();
  cal     jsonb;
  ini     timestamptz;
  fin     timestamptz;
  activo  boolean;
  e       public.eventos_jugador%rowtype;
  cfg     jsonb;
  total   int;
  tengo   int;
  carta   jsonb := null;
  mis     jsonb;
  paso    int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  cal := public.evento_calendario();
  ini := (cal ->> 'inicio')::timestamptz;
  fin := (cal ->> 'fin')::timestamptz;
  activo := now() >= ini and now() < fin;

  select valor into cfg from public.configuracion where clave = 'evento_cartas';
  cfg := coalesce(cfg, '[]'::jsonb);
  select count(*) into total from public.evento_misiones_def;

  select * into e from public.eventos_jugador where jugador_id = uid and evento = (cal ->> 'id');
  paso := coalesce(e.paso, 0);

  select count(*) into tengo
    from jsonb_array_elements_text(cfg) x
    join public.inventario i on i.carta_id = x::int and i.jugador_id = uid and i.cantidad > 0;

  if e.figura_carta is not null then
    select jsonb_build_object('id', c.id, 'nombre', c.nombre, 'rareza', c.rareza, 'archivo', c.archivo)
      into carta from public.cartas c where c.id = e.figura_carta;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'orden', d.orden, 'titulo', d.titulo, 'meta', d.meta, 'premio', d.premio,
           'estado', case when d.orden <= paso then 'reclamada'
                          when d.orden = paso + 1 then 'activa' else 'bloqueada' end,
           'progreso', case when d.orden <= paso then d.meta
                            when d.orden = paso + 1 then coalesce(e.progreso, 0) else 0 end)
         order by d.orden), '[]'::jsonb)
    into mis from public.evento_misiones_def d;

  return jsonb_build_object(
    'ahora', now(),
    'estado', case when activo then 'activo' else 'proximo' end,
    'id', cal ->> 'id',
    'prueba', (cal ->> 'prueba')::boolean,
    'inicio', ini,
    'fin', fin,
    'misiones', mis,
    'total', total,
    'figuras', tengo,
    'figuras_total', jsonb_array_length(cfg),
    'figura_reclamada', coalesce(e.figura_reclamada, false),
    'figura_lista', activo and total > 0 and paso >= total and not coalesce(e.figura_reclamada, false),
    'carta', carta);
end;
$$;

create or replace function public.reclamar_evento_mision()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  cal jsonb;
  eid text;
  e   public.eventos_jugador%rowtype;
  d   public.evento_misiones_def%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  perform 1 from public.jugadores where id = uid for update;

  cal := public.evento_calendario();
  eid := cal ->> 'id';
  if now() < (cal ->> 'inicio')::timestamptz or now() >= (cal ->> 'fin')::timestamptz then
    raise exception 'El evento no esta activo';
  end if;

  select * into e from public.eventos_jugador where jugador_id = uid and evento = eid for update;
  if not found then
    raise exception 'Aun no completas esta mision';
  end if;

  select * into d from public.evento_misiones_def where orden = e.paso + 1;
  if not found then
    raise exception 'Ya completaste todas las misiones';
  end if;
  if e.progreso < d.meta then
    raise exception 'Aun no completas esta mision';
  end if;

  update public.eventos_jugador set paso = paso + 1, progreso = 0
   where jugador_id = uid and evento = eid;
  perform public.premiar(uid, d.premio);

  return jsonb_build_object('orden', d.orden, 'premio', d.premio);
end;
$$;

create or replace function public.reclamar_figura_evento()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid      uuid := auth.uid();
  cal      jsonb;
  eid      text;
  e        public.eventos_jugador%rowtype;
  cfg      jsonb;
  total    int;
  cid      int;
  c        public.cartas%rowtype;
  es_nueva boolean;
  premio   jsonb;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  perform 1 from public.jugadores where id = uid for update;

  cal := public.evento_calendario();
  eid := cal ->> 'id';
  if now() < (cal ->> 'inicio')::timestamptz or now() >= (cal ->> 'fin')::timestamptz then
    raise exception 'El evento no esta activo';
  end if;

  select count(*) into total from public.evento_misiones_def;
  select * into e from public.eventos_jugador where jugador_id = uid and evento = eid for update;
  if not found or e.paso < total then
    raise exception 'Primero completa todas las misiones';
  end if;
  if e.figura_reclamada then
    raise exception 'Ya reclamaste la figura de este evento';
  end if;

  select valor into cfg from public.configuracion where clave = 'evento_cartas';
  cfg := coalesce(cfg, '[]'::jsonb);

  -- la primera figura de la lista que existe en el catalogo y que el jugador aun no tiene
  select c2.id into cid
    from jsonb_array_elements_text(cfg) with ordinality t(v, ord)
    join public.cartas c2 on c2.id = t.v::int and c2.activa
   where not exists (select 1 from public.inventario i
                      where i.jugador_id = uid and i.carta_id = c2.id and i.cantidad > 0)
   order by t.ord
   limit 1;

  if cid is null then
    -- ¿le faltan figuras que todavia no estan cargadas en el catalogo?
    if exists (select 1 from jsonb_array_elements_text(cfg) x
                where not exists (select 1 from public.inventario i
                                   where i.jugador_id = uid and i.carta_id = x::int and i.cantidad > 0)) then
      raise exception 'La figura de este evento aun no esta lista, vuelve mas tarde';
    end if;
    -- ya tiene todas: recibe un premio en su lugar
    select valor into premio from public.configuracion where clave = 'evento_repetido';
    premio := coalesce(premio, '{"creditos":20}'::jsonb);
    perform public.premiar(uid, premio);
    update public.eventos_jugador set figura_reclamada = true where jugador_id = uid and evento = eid;
    return jsonb_build_object('carta', null, 'premio', premio);
  end if;

  insert into public.inventario (jugador_id, carta_id, cantidad)
  values (uid, cid, 1)
  on conflict (jugador_id, carta_id)
  do update set cantidad = public.inventario.cantidad + 1
  returning (cantidad = 1) into es_nueva;

  update public.eventos_jugador set figura_reclamada = true, figura_carta = cid
   where jugador_id = uid and evento = eid;

  select * into c from public.cartas where id = cid;
  return jsonb_build_object(
    'carta', jsonb_build_object('id', c.id, 'nombre', c.nombre, 'rareza', c.rareza,
                                'archivo', c.archivo, 'nueva', es_nueva),
    'premio', null);
end;
$$;

-- 5. ALBUM DE 127 CARTAS: logros y estadisticas -----------------------------------------------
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
    select count(*) into v from public.inventario where jugador_id = uid and pegada and carta_id <= 127;
  elsif p_contador = 'hojas' then
    -- hoja 0: carta 1 | hojas 1..12: de 9 cartas (2-109) | hoja 13: cartas 110-118 | hoja 14: cartas 119-127
    select count(*) into v from (
      select pg from (
        select case when carta_id = 1 then 0
                    when carta_id <= 109 then (carta_id - 2) / 9 + 1
                    when carta_id <= 118 then 13
                    else 14 end as pg
        from public.inventario where jugador_id = uid and pegada and carta_id <= 127
      ) x group by pg
      having count(*) = case when pg = 0 then 1 else 9 end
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

update public.logros_def
   set titulo = 'Álbum completo', descripcion = 'Pega las 127 cartas', meta = 127
 where clave = 'pegadas_112';

-- 6. PERMISOS ----------------------------------------------------------------------------------
revoke execute on function public.evento_calendario()                    from public, anon, authenticated;
revoke execute on function public.evento_sumar(uuid, text, int)          from public, anon, authenticated;

revoke execute on function public.ver_evento()               from public, anon;
revoke execute on function public.reclamar_evento_mision()   from public, anon;
revoke execute on function public.reclamar_figura_evento()   from public, anon;

grant execute on function public.ver_evento()               to authenticated;
grant execute on function public.reclamar_evento_mision()   to authenticated;
grant execute on function public.reclamar_figura_evento()   to authenticated;

commit;

notify pgrst, 'reload schema';

-- =====================================================================================
-- MODO PRUEBA (no se ejecuta solo). Sirve para ver el evento sin esperar al dia 30.
-- IMPORTANTE: la carta 113 tiene que existir en la tabla "cartas" (imagen + generar_sql_cartas.js),
-- si no, al final saldra "La figura de este evento aun no esta lista".
--
-- 1) Empezar una prueba: el evento comienza en 2 minutos y dura 3 horas.
--    Recarga la pagina: veras el contador en Inicio y, al llegar a 0, se abren las misiones.
--
--   insert into public.configuracion (clave, valor)
--   values ('evento_prueba', jsonb_build_object('inicio', now() + interval '2 minutes', 'horas', 3))
--   on conflict (clave) do update set valor = excluded.valor;
--
--   (para que empiece ya mismo: usa  now() - interval '1 minute'  en lugar de  now() + interval '2 minutes')
--
-- 2) Terminar la prueba y dejarlo todo como estaba (corre las 3 lineas):
--
--   delete from public.configuracion  where clave  = 'evento_prueba';
--   delete from public.eventos_jugador where evento = 'prueba';
--   -- opcional: quitarte la figura que ganaste de prueba (cambia TU_ID por tu ID de jugador)
--   -- delete from public.inventario where carta_id = 113
--   --   and jugador_id = (select id from public.jugadores where codigo = 'TU_ID');
-- =====================================================================================
