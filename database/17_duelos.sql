-- ALBUM BRAWL - Script 17: DUELOS con tu pareja (3 juegos por turnos con apuesta de monedas y creditos)
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 16). Se puede repetir sin romper nada.
--
-- Juegos: Conecta 4, Memoria en pareja y Dados (llegar a 50 puntos).
-- Como funciona la apuesta:
--   * Al retar, la apuesta del retador se descuenta y queda guardada. Si la pareja rechaza, no responde en 30 min
--     o se cancela, se devuelve.
--   * Al aceptar, tambien se descuenta la apuesta de la pareja. El que gana recibe todo el pozo (las dos apuestas).
--   * Empate: a cada uno se le devuelve su apuesta.
--   * Si a alguien se le acaba el tiempo de su turno (3 min) o se rinde, gana el otro.
-- Todo lo decide el servidor: la pagina solo muestra el tablero y manda la jugada.
-- La disposicion secreta de la Memoria vive en el servidor y nunca se envia a la pagina.

begin;

-- 1. CONFIGURACION (editable sin tocar codigo) ----------------------------------------------
insert into public.configuracion (clave, valor) values
  ('duelos', '{"max_monedas":1000,"max_creditos":50,"turno_seg":180,"invitacion_min":30,"meta_dados":50}')
on conflict (clave) do nothing;

-- 2. TABLA -------------------------------------------------------------------------------------
create table if not exists public.duelos (
  id               bigint generated always as identity primary key,
  tipo             text not null check (tipo in ('conecta4', 'memoria', 'dados')),
  a                uuid not null references public.jugadores(id) on delete cascade,   -- quien reta
  b                uuid not null references public.jugadores(id) on delete cascade,   -- quien es retado
  estado           text not null default 'pendiente' check (estado in ('pendiente', 'jugando', 'terminado', 'cancelado')),
  apuesta_monedas  int  not null default 0 check (apuesta_monedas >= 0),
  apuesta_creditos int  not null default 0 check (apuesta_creditos >= 0),
  turno            uuid,
  ganador          uuid,
  motivo           text,                                  -- victoria, empate, tiempo, rendicion, rechazado, cancelado, vencida
  pub              jsonb not null default '{}'::jsonb,    -- lo que ven los dos jugadores
  sec              jsonb not null default '{}'::jsonb,    -- secreto del servidor (no sale nunca)
  version          int  not null default 0,
  turno_vence      timestamptz,
  visto_a          boolean not null default false,
  visto_b          boolean not null default false,
  creado_en        timestamptz not null default now(),
  terminado_en     timestamptz
);
create index if not exists duelos_a on public.duelos (a, id desc);
create index if not exists duelos_b on public.duelos (b, id desc);
alter table public.duelos enable row level security;     -- sin politicas: solo las funciones de abajo

-- 3. AYUDAS INTERNAS ----------------------------------------------------------------------------
create or replace function public.jsonb_a_int(j jsonb)
returns int[]
language sql
immutable
set search_path = ''
as $$
  select coalesce(array_agg(t.x::int order by t.o), '{}'::int[])
    from jsonb_array_elements_text(coalesce(j, '[]'::jsonb)) with ordinality t(x, o);
$$;

-- Si la ficha puesta en idx (0-based) forma 4 en linea, devuelve las casillas; si no, vacio
create or replace function public.c4_linea(tab int[], idx int)
returns int[]
language plpgsql
immutable
set search_path = ''
as $$
declare
  dirs  int[] := array[[0,1],[1,0],[1,1],[1,-1]];
  r int := idx / 7;
  c int := idx % 7;
  me int := tab[idx + 1];
  k int; dr int; dc int; r2 int; c2 int;
  celdas int[];
begin
  for k in 1 .. 4 loop
    dr := dirs[k][1]; dc := dirs[k][2];
    celdas := array[idx];
    r2 := r + dr; c2 := c + dc;
    while r2 between 0 and 5 and c2 between 0 and 6 and tab[r2 * 7 + c2 + 1] = me loop
      celdas := celdas || (r2 * 7 + c2);
      r2 := r2 + dr; c2 := c2 + dc;
    end loop;
    r2 := r - dr; c2 := c - dc;
    while r2 between 0 and 5 and c2 between 0 and 6 and tab[r2 * 7 + c2 + 1] = me loop
      celdas := celdas || (r2 * 7 + c2);
      r2 := r2 - dr; c2 := c2 - dc;
    end loop;
    if array_length(celdas, 1) >= 4 then
      return celdas;
    end if;
  end loop;
  return '{}'::int[];
end;
$$;

-- El duelo tal como lo ve un jugador (sin el secreto)
create or replace function public.duelo_json(d public.duelos, uid uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  soy_a boolean := (d.a = uid);
  rival text;
begin
  select nombre into rival from public.jugadores where id = case when soy_a then d.b else d.a end;
  return jsonb_build_object(
    'id', d.id, 'tipo', d.tipo, 'estado', d.estado,
    'yo', case when soy_a then 1 else 2 end,
    'soy_retador', soy_a,
    'rival', rival,
    'apuesta_monedas', d.apuesta_monedas, 'apuesta_creditos', d.apuesta_creditos,
    'turno_mio', (d.estado = 'jugando' and d.turno = uid),
    'turno_vence', d.turno_vence,
    'ganador_yo', case when d.ganador is null then null else (d.ganador = uid) end,
    'motivo', d.motivo,
    'pub', d.pub,
    'version', d.version);
end;
$$;

-- Termina un duelo en juego y paga el pozo (g = ganador, null = empate)
create or replace function public.duelo_terminar(p_id bigint, g uuid, p_motivo text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  d public.duelos%rowtype;
begin
  select * into d from public.duelos where id = p_id for update;
  if not found or d.estado <> 'jugando' then
    return;
  end if;

  update public.duelos
     set estado = 'terminado', ganador = g, motivo = p_motivo, turno = null, turno_vence = null,
         terminado_en = now(), version = version + 1
   where id = p_id;

  if g is null then
    perform public.premiar(d.a, jsonb_build_object('monedas', d.apuesta_monedas, 'creditos', d.apuesta_creditos));
    perform public.premiar(d.b, jsonb_build_object('monedas', d.apuesta_monedas, 'creditos', d.apuesta_creditos));
  else
    perform public.premiar(g, jsonb_build_object('monedas', d.apuesta_monedas * 2, 'creditos', d.apuesta_creditos * 2));
  end if;
end;
$$;

-- Resuelve lo que se haya vencido: invitaciones sin respuesta y turnos sin jugar
create or replace function public.duelos_limpiar(uid uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  d   public.duelos%rowtype;
  cfg jsonb;
  inv int;
begin
  select valor into cfg from public.configuracion where clave = 'duelos';
  inv := coalesce((cfg ->> 'invitacion_min')::int, 30);

  for d in select * from public.duelos
            where (a = uid or b = uid) and estado in ('pendiente', 'jugando')
            for update
  loop
    if d.estado = 'pendiente' and d.creado_en < now() - make_interval(mins => inv) then
      perform public.premiar(d.a, jsonb_build_object('monedas', d.apuesta_monedas, 'creditos', d.apuesta_creditos));
      update public.duelos
         set estado = 'cancelado', motivo = 'vencida', visto_b = true, version = version + 1
       where id = d.id;
    elsif d.estado = 'jugando' and d.turno_vence is not null and d.turno_vence < now() then
      perform public.duelo_terminar(d.id, case when d.turno = d.a then d.b else d.a end, 'tiempo');
    end if;
  end loop;
end;
$$;

-- 4. LOS TRES JUEGOS ----------------------------------------------------------------------------
-- Cada uno recibe el duelo, quien juega y la jugada (p_a) y devuelve:
--   {pub, sec?, turno (uuid de quien sigue), fin (bool), ganador (uuid o null = empate)}

-- CONECTA 4: tablero de 7 columnas x 6 filas. p_a = columna (0-6). Quien reta es la ficha 1.
create or replace function public.duelo_mover_conecta4(d public.duelos, uid uuid, p_a int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  tab   int[] := public.jsonb_a_int(d.pub -> 'tab');
  me    int := case when d.a = uid then 1 else 2 end;
  otro  uuid := case when d.a = uid then d.b else d.a end;
  r     int := -1;
  i     int;
  idx   int;
  linea int[];
begin
  if p_a is null or p_a < 0 or p_a > 6 then
    raise exception 'Columna no valida';
  end if;
  for i in reverse 5 .. 0 loop
    if tab[i * 7 + p_a + 1] = 0 then
      r := i;
      exit;
    end if;
  end loop;
  if r < 0 then
    raise exception 'Esa columna esta llena';
  end if;

  idx := r * 7 + p_a;
  tab[idx + 1] := me;
  linea := public.c4_linea(tab, idx);

  return jsonb_build_object(
    'pub', jsonb_build_object('tab', to_jsonb(tab), 'ult', idx, 'linea', to_jsonb(linea)),
    'turno', otro,
    'fin', (array_length(linea, 1) is not null) or (0 <> all (tab)),
    'ganador', case when array_length(linea, 1) is not null then to_jsonb(uid) else null end);
end;
$$;

-- MEMORIA EN PAREJA: 16 cartas (8 parejas) boca abajo. p_a = posicion (0-15).
-- Si aciertas la pareja, sumas un punto y sigues. Si fallas, pasa el turno. Gana quien junte mas parejas.
create or replace function public.duelo_mover_memoria(d public.duelos, uid uuid, p_a int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v     int[] := public.jsonb_a_int(d.pub -> 'v');       -- carta visible en cada posicion (0 = boca abajo)
  dd    int[] := public.jsonb_a_int(d.pub -> 'd');       -- 1 o 2 = quien se llevo esa pareja
  mal   int[] := public.jsonb_a_int(d.pub -> 'mal');     -- las 2 del ultimo fallo, todavia a la vista
  pts   int[] := public.jsonb_a_int(d.pub -> 'pts');
  lay   int[] := public.jsonb_a_int(d.sec -> 'c');       -- disposicion secreta
  p1    int := (d.pub ->> 'p1')::int;                    -- primera carta volteada de este turno (-1 = ninguna)
  me    int := case when d.a = uid then 1 else 2 end;
  otro  uuid := case when d.a = uid then d.b else d.a end;
  turno uuid := uid;
  fin   boolean := false;
  gana  uuid := null;
  x     int;
begin
  if p_a is null or p_a < 0 or p_a > 15 then
    raise exception 'Carta no valida';
  end if;
  if dd[p_a + 1] <> 0 or v[p_a + 1] <> 0 then
    raise exception 'Esa carta ya esta descubierta';
  end if;

  -- las dos cartas del fallo anterior se vuelven a tapar
  if array_length(mal, 1) is not null then
    foreach x in array mal loop
      v[x + 1] := 0;
    end loop;
    mal := '{}'::int[];
  end if;

  v[p_a + 1] := lay[p_a + 1];

  if p1 < 0 then
    p1 := p_a;                                  -- primera carta: sigues jugando
  elsif lay[p_a + 1] = lay[p1 + 1] then
    dd[p_a + 1] := me;                          -- pareja: punto y turno extra
    dd[p1 + 1] := me;
    pts[me] := pts[me] + 1;
    p1 := -1;
    if pts[1] + pts[2] = 8 then
      fin := true;
      gana := case when pts[1] > pts[2] then d.a when pts[2] > pts[1] then d.b else null end;
    end if;
  else
    mal := array[p1, p_a];                      -- fallo: se quedan a la vista y pasa el turno
    p1 := -1;
    turno := otro;
  end if;

  return jsonb_build_object(
    'pub', jsonb_build_object('v', to_jsonb(v), 'd', to_jsonb(dd), 'p1', p1, 'mal', to_jsonb(mal), 'pts', to_jsonb(pts)),
    'turno', turno,
    'fin', fin,
    'ganador', case when gana is null then null else to_jsonb(gana) end);
end;
$$;

-- DADOS: p_a = 1 tirar, 2 guardar. Con un 1 pierdes los puntos del turno. Gana quien llegue a la meta (50).
create or replace function public.duelo_mover_dados(d public.duelos, uid uuid, p_a int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  tot   int[] := public.jsonb_a_int(d.pub -> 'tot');
  pot   int := (d.pub ->> 'pot')::int;
  meta  int := (d.pub ->> 'meta')::int;
  me    int := case when d.a = uid then 1 else 2 end;
  otro  uuid := case when d.a = uid then d.b else d.a end;
  turno uuid := uid;
  dado  int := 0;
  perdido  int := 0;
  guardado int := 0;
  fin   boolean := false;
  gana  uuid := null;
begin
  if p_a = 1 then
    dado := 1 + floor(random() * 6)::int;
    if dado = 1 then
      perdido := pot;
      pot := 0;
      turno := otro;
    else
      pot := pot + dado;
      if tot[me] + pot >= meta then
        tot[me] := tot[me] + pot;
        guardado := pot;
        pot := 0;
        fin := true;
        gana := uid;
      end if;
    end if;
  elsif p_a = 2 then
    if pot = 0 then
      raise exception 'Tira al menos una vez antes de guardar';
    end if;
    tot[me] := tot[me] + pot;
    guardado := pot;
    pot := 0;
    turno := otro;
  else
    raise exception 'Jugada no valida';
  end if;

  return jsonb_build_object(
    'pub', jsonb_build_object('meta', meta, 'tot', to_jsonb(tot), 'pot', pot, 'dado', dado,
                              'quien', me, 'perdido', perdido, 'guardado', guardado),
    'turno', turno,
    'fin', fin,
    'ganador', case when gana is null then null else to_jsonb(gana) end);
end;
$$;

-- 5. FUNCIONES PARA LA PAGINA ----------------------------------------------------------------------
-- Estado de los duelos: tu pareja, el duelo actual (o el ultimo resultado sin ver), historial y balance
create or replace function public.ver_duelos()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid    uuid := auth.uid();
  cfg    jsonb;
  par    jsonb;
  actual jsonb := null;
  d      public.duelos%rowtype;
  hist   jsonb;
  bal    jsonb;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  perform public.duelos_limpiar(uid);

  select valor into cfg from public.configuracion where clave = 'duelos';

  select jsonb_build_object('id', j.id, 'nombre', j.nombre) into par
    from public.amistades a
    join public.jugadores j on j.id = case when a.de = uid then a.para else a.de end
   where a.estado = 'aceptada' and (a.de = uid or a.para = uid);

  select * into d from public.duelos
   where (a = uid and not visto_a) or (b = uid and not visto_b)
   order by (estado in ('pendiente', 'jugando')) desc, id desc
   limit 1;
  if found then
    actual := public.duelo_json(d, uid);
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', h.id, 'tipo', h.tipo, 'gane', case when h.ganador is null then null else (h.ganador = uid) end,
           'apuesta_monedas', h.apuesta_monedas, 'apuesta_creditos', h.apuesta_creditos,
           'motivo', h.motivo, 'terminado_en', h.terminado_en) order by h.id desc), '[]'::jsonb)
    into hist
    from (select * from public.duelos
           where (a = uid or b = uid) and estado = 'terminado'
           order by id desc limit 8) h;

  select jsonb_build_object(
           'ganados',  count(*) filter (where ganador = uid),
           'perdidos', count(*) filter (where ganador is not null and ganador <> uid),
           'empates',  count(*) filter (where ganador is null),
           'neto_monedas',  coalesce(sum(case when ganador is null then 0 when ganador = uid then apuesta_monedas else -apuesta_monedas end), 0),
           'neto_creditos', coalesce(sum(case when ganador is null then 0 when ganador = uid then apuesta_creditos else -apuesta_creditos end), 0))
    into bal
    from public.duelos where (a = uid or b = uid) and estado = 'terminado';

  return jsonb_build_object('ahora', now(), 'config', cfg, 'pareja', par,
                            'actual', actual, 'historial', hist, 'balance', bal);
end;
$$;

-- Retar a tu pareja: la apuesta del retador queda guardada hasta que se resuelva
create or replace function public.retar_duelo(p_tipo text, p_monedas int, p_creditos int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid  uuid := auth.uid();
  cfg  jsonb;
  otro uuid;
  nid  bigint;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_tipo not in ('conecta4', 'memoria', 'dados') then
    raise exception 'Juego no valido';
  end if;
  select valor into cfg from public.configuracion where clave = 'duelos';
  if p_monedas is null or p_creditos is null or p_monedas < 0 or p_creditos < 0
     or p_monedas > coalesce((cfg ->> 'max_monedas')::int, 1000)
     or p_creditos > coalesce((cfg ->> 'max_creditos')::int, 50) then
    raise exception 'Apuesta no valida';
  end if;

  select case when a.de = uid then a.para else a.de end into otro
    from public.amistades a
   where a.estado = 'aceptada' and (a.de = uid or a.para = uid);
  if not found then
    raise exception 'Primero tienes que vincularte con tu pareja';
  end if;

  perform 1 from public.jugadores where id in (uid, otro) order by id for update;
  perform public.duelos_limpiar(uid);

  if exists (select 1 from public.duelos
              where estado in ('pendiente', 'jugando') and ((a = uid and b = otro) or (a = otro and b = uid))) then
    raise exception 'Ya hay un duelo en curso con tu pareja';
  end if;

  update public.jugadores
     set monedas = monedas - p_monedas, creditos = creditos - p_creditos
   where id = uid and monedas >= p_monedas and creditos >= p_creditos;
  if not found then
    raise exception 'No tienes saldo suficiente para esa apuesta';
  end if;

  -- los resultados viejos del retador ya no hacen falta
  update public.duelos set visto_a = true where a = uid and estado in ('terminado', 'cancelado');
  update public.duelos set visto_b = true where b = uid and estado in ('terminado', 'cancelado');

  insert into public.duelos (tipo, a, b, apuesta_monedas, apuesta_creditos)
  values (p_tipo, uid, otro, p_monedas, p_creditos)
  returning id into nid;

  return jsonb_build_object('id', nid);
end;
$$;

-- Aceptar o rechazar un reto (solo el retado)
create or replace function public.responder_duelo(p_id bigint, p_aceptar boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid   uuid := auth.uid();
  d     public.duelos%rowtype;
  cfg   jsonb;
  seg   int;
  meta  int;
  ids   int[];
  lay   int[];
  v_pub jsonb;
  v_sec jsonb := '{}'::jsonb;
  prim  uuid;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  perform public.duelos_limpiar(uid);

  select * into d from public.duelos where id = p_id for update;
  if not found or d.b <> uid or d.estado <> 'pendiente' then
    raise exception 'Ese reto ya no esta disponible';
  end if;

  if not coalesce(p_aceptar, false) then
    perform public.premiar(d.a, jsonb_build_object('monedas', d.apuesta_monedas, 'creditos', d.apuesta_creditos));
    update public.duelos
       set estado = 'cancelado', motivo = 'rechazado', visto_b = true, version = version + 1
     where id = d.id;
    return jsonb_build_object('estado', 'rechazado');
  end if;

  select valor into cfg from public.configuracion where clave = 'duelos';
  seg  := coalesce((cfg ->> 'turno_seg')::int, 180);
  meta := coalesce((cfg ->> 'meta_dados')::int, 50);

  perform 1 from public.jugadores where id in (d.a, d.b) order by id for update;
  update public.jugadores
     set monedas = monedas - d.apuesta_monedas, creditos = creditos - d.apuesta_creditos
   where id = uid and monedas >= d.apuesta_monedas and creditos >= d.apuesta_creditos;
  if not found then
    raise exception 'No tienes saldo suficiente para aceptar esta apuesta';
  end if;

  if d.tipo = 'conecta4' then
    v_pub := jsonb_build_object('tab', to_jsonb(array_fill(0, array[42])), 'ult', -1, 'linea', '[]'::jsonb);
  elsif d.tipo = 'memoria' then
    ids := array(select id from public.cartas where activa and id <= 112 order by random() limit 8);
    if coalesce(array_length(ids, 1), 0) < 8 then
      raise exception 'No hay suficientes cartas para jugar Memoria';
    end if;
    lay := array(select x from unnest(ids || ids) x order by random());
    v_pub := jsonb_build_object('v', to_jsonb(array_fill(0, array[16])), 'd', to_jsonb(array_fill(0, array[16])),
                                'p1', -1, 'mal', '[]'::jsonb, 'pts', '[0,0]'::jsonb);
    v_sec := jsonb_build_object('c', to_jsonb(lay));
  else
    v_pub := jsonb_build_object('meta', meta, 'tot', '[0,0]'::jsonb, 'pot', 0, 'dado', 0,
                                'quien', 0, 'perdido', 0, 'guardado', 0);
  end if;

  prim := case when random() < 0.5 then d.a else d.b end;       -- el que empieza se sortea
  update public.duelos
     set estado = 'jugando', pub = v_pub, sec = v_sec, turno = prim, version = 1,
         turno_vence = now() + make_interval(secs => seg)
   where id = d.id;

  return jsonb_build_object('estado', 'jugando');
end;
$$;

-- El retador cancela un reto que nadie ha aceptado
create or replace function public.cancelar_duelo(p_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  d   public.duelos%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into d from public.duelos where id = p_id for update;
  if not found or d.a <> uid or d.estado <> 'pendiente' then
    raise exception 'Ese reto ya no se puede cancelar';
  end if;
  perform public.premiar(d.a, jsonb_build_object('monedas', d.apuesta_monedas, 'creditos', d.apuesta_creditos));
  update public.duelos
     set estado = 'cancelado', motivo = 'cancelado', visto_a = true, visto_b = true, version = version + 1
   where id = d.id;
end;
$$;

-- Hacer una jugada
create or replace function public.mover_duelo(p_id bigint, p_a int default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  d   public.duelos%rowtype;
  cfg jsonb;
  res jsonb;
  g   uuid;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  perform public.duelos_limpiar(uid);

  select * into d from public.duelos where id = p_id for update;
  if not found or (d.a <> uid and d.b <> uid) then
    raise exception 'Duelo no encontrado';
  end if;
  if d.estado <> 'jugando' then
    raise exception 'Esta partida ya termino';
  end if;
  if d.turno <> uid then
    raise exception 'No es tu turno';
  end if;

  res := case d.tipo
           when 'conecta4' then public.duelo_mover_conecta4(d, uid, p_a)
           when 'memoria'  then public.duelo_mover_memoria(d, uid, p_a)
           else public.duelo_mover_dados(d, uid, p_a)
         end;

  select valor into cfg from public.configuracion where clave = 'duelos';
  update public.duelos
     set pub = res -> 'pub', version = version + 1,
         turno = (res ->> 'turno')::uuid,
         turno_vence = now() + make_interval(secs => coalesce((cfg ->> 'turno_seg')::int, 180))
   where id = d.id;

  if (res ->> 'fin')::boolean then
    g := (res ->> 'ganador')::uuid;
    perform public.duelo_terminar(d.id, g, case when g is null then 'empate' else 'victoria' end);
  end if;

  select * into d from public.duelos where id = p_id;
  return public.duelo_json(d, uid);
end;
$$;

-- Rendirse: gana tu pareja
create or replace function public.rendirse_duelo(p_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  d   public.duelos%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into d from public.duelos where id = p_id for update;
  if not found or (d.a <> uid and d.b <> uid) or d.estado <> 'jugando' then
    raise exception 'Esta partida ya termino';
  end if;
  perform public.duelo_terminar(d.id, case when d.a = uid then d.b else d.a end, 'rendicion');
end;
$$;

-- Marcar como visto el resultado de un duelo (para que deje de aparecer)
create or replace function public.visto_duelo(p_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  update public.duelos set visto_a = true where id = p_id and a = uid and estado in ('terminado', 'cancelado');
  update public.duelos set visto_b = true where id = p_id and b = uid and estado in ('terminado', 'cancelado');
end;
$$;

-- 6. PERMISOS ---------------------------------------------------------------------------------------
revoke execute on function public.jsonb_a_int(jsonb)                         from public, anon, authenticated;
revoke execute on function public.c4_linea(int[], int)                       from public, anon, authenticated;
revoke execute on function public.duelo_json(public.duelos, uuid)            from public, anon, authenticated;
revoke execute on function public.duelo_terminar(bigint, uuid, text)         from public, anon, authenticated;
revoke execute on function public.duelos_limpiar(uuid)                       from public, anon, authenticated;
revoke execute on function public.duelo_mover_conecta4(public.duelos, uuid, int) from public, anon, authenticated;
revoke execute on function public.duelo_mover_memoria(public.duelos, uuid, int)  from public, anon, authenticated;
revoke execute on function public.duelo_mover_dados(public.duelos, uuid, int)    from public, anon, authenticated;

revoke execute on function public.ver_duelos()                         from public, anon;
revoke execute on function public.retar_duelo(text, int, int)          from public, anon;
revoke execute on function public.responder_duelo(bigint, boolean)     from public, anon;
revoke execute on function public.cancelar_duelo(bigint)               from public, anon;
revoke execute on function public.mover_duelo(bigint, int)             from public, anon;
revoke execute on function public.rendirse_duelo(bigint)               from public, anon;
revoke execute on function public.visto_duelo(bigint)                  from public, anon;

grant execute on function public.ver_duelos()                         to authenticated;
grant execute on function public.retar_duelo(text, int, int)          to authenticated;
grant execute on function public.responder_duelo(bigint, boolean)     to authenticated;
grant execute on function public.cancelar_duelo(bigint)               to authenticated;
grant execute on function public.mover_duelo(bigint, int)             to authenticated;
grant execute on function public.rendirse_duelo(bigint)               to authenticated;
grant execute on function public.visto_duelo(bigint)                  to authenticated;

commit;

notify pgrst, 'reload schema';

-- ============================================================================================
-- COMANDOS UTILES
-- ============================================================================================
-- Apuesta maxima, tiempo por turno (segundos), minutos que dura un reto sin respuesta y meta de los Dados:
--   update public.configuracion set valor = '{"max_monedas":1000,"max_creditos":50,"turno_seg":180,"invitacion_min":30,"meta_dados":50}' where clave = 'duelos';
-- Si algun duelo se queda trabado, devolverle la apuesta a los dos y cerrarlo (cambia 1 por el id del duelo):
--   select public.duelo_terminar(1, null, 'empate');
