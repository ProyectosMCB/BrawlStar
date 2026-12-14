-- ALBUM BRAWL - Script 12: minijuegos (Memoria, Reflejos, Sigue la carta, Simón, Atrapa sobres y Cálculo rápido)
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 10).
-- No borra tablas ni datos. Se puede ejecutar de nuevo sin romper nada.
--
-- Reglas:
--  * Cada minijuego tiene 20 oportunidades POR DIA (el dia cambia a medianoche, hora de Lima).
--  * La oportunidad se gasta al EMPEZAR la partida (si sales a mitad, la pierdes).
--  * El servidor es quien cuenta las oportunidades y paga el premio (la pagina no puede saltarse el limite).
--  * Premio en MONEDAS segun el puntaje (0-100): monedas = floor(max_monedas * puntaje / 100).
--  * Si una partida termina antes de "min_seg" segundos se considera trampa y no paga.
--  * Cada partida terminada suma a las misiones "Juega N minijuegos" y a los logros de minijuegos.
--
-- Todo es editable sin tocar codigo: tabla "configuracion", clave "minijuegos" (ver el final del archivo).

begin;

-- 1. CONFIGURACION ---------------------------------------------------------------------
insert into public.configuracion (clave, valor) values
  ('minijuegos',
   '{"limite_dia":20,"juegos":{"memoria":{"max_monedas":20,"min_seg":8},"reflejos":{"max_monedas":12,"min_seg":6},"sigue":{"max_monedas":15,"min_seg":15},"simon":{"max_monedas":15,"min_seg":5},"atrapa":{"max_monedas":15,"min_seg":18},"calculo":{"max_monedas":15,"min_seg":8}}}')
on conflict (clave) do nothing;

-- 2. TABLA DE PARTIDAS -----------------------------------------------------------------
-- Sin politicas: nadie la lee ni la escribe desde la pagina, solo las funciones de abajo.
create table if not exists public.minijuego_partidas (
  id         bigint generated always as identity primary key,
  jugador_id uuid not null references public.jugadores(id) on delete cascade,
  juego      text not null,
  dia        date not null,                    -- dia de Lima en que empezo
  inicio     timestamptz not null default now(),
  fin        timestamptz,                      -- null = no termino (cuenta igual como usada)
  puntaje    int,
  monedas    int not null default 0
);
create index if not exists minijuego_partidas_jug_dia
  on public.minijuego_partidas (jugador_id, dia, juego);
alter table public.minijuego_partidas enable row level security;

-- 3. MISIONES Y LOGROS NUEVOS ------------------------------------------------------------
insert into public.misiones_def (clave, tipo, titulo, evento, meta, premio) values
  ('d_juegos3',  'diaria',  'Juega 3 minijuegos',  'minijuego_jugado',  3, '{"monedas":60}'),
  ('d_juegos8',  'diaria',  'Juega 8 minijuegos',  'minijuego_jugado',  8, '{"monedas":120,"creditos":1}'),
  ('s_juegos30', 'semanal', 'Juega 30 minijuegos', 'minijuego_jugado', 30, '{"creditos":6,"monedas":200}')
on conflict (clave) do nothing;

insert into public.logros_def (clave, titulo, descripcion, emoji, contador, meta, premio, orden) values
  ('juegos_25',  'Jugador',               'Juega 25 minijuegos',  '🎮', 'minijuego_jugado',  25, '{"creditos":3}', 90),
  ('juegos_200', 'Maestro de minijuegos', 'Juega 200 minijuegos', '🕹️', 'minijuego_jugado', 200, '{"creditos":12,"sobres":1}', 91)
on conflict (clave) do nothing;

-- 4. FUNCIONES PARA LA PAGINA ------------------------------------------------------------
-- Cuantas oportunidades le quedan hoy en cada minijuego
create or replace function public.ver_minijuegos()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid    uuid := auth.uid();
  hoy    date := public.hoy_lima();
  cfg    jsonb;
  lim    int;
  g      record;
  usadas int;
  salida jsonb := '[]'::jsonb;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select valor into cfg from public.configuracion where clave = 'minijuegos';
  if cfg is null then
    raise exception 'Los minijuegos no estan configurados';
  end if;
  lim := coalesce((cfg ->> 'limite_dia')::int, 20);

  for g in select key as juego, value as datos from jsonb_each(cfg -> 'juegos') order by key loop
    select count(*) into usadas from public.minijuego_partidas
     where jugador_id = uid and dia = hoy and juego = g.juego;
    salida := salida || jsonb_build_array(jsonb_build_object(
      'juego', g.juego,
      'usadas', usadas,
      'limite', lim,
      'restantes', greatest(lim - usadas, 0),
      'max_monedas', coalesce((g.datos ->> 'max_monedas')::int, 10)));
  end loop;

  return jsonb_build_object('dia', hoy, 'limite', lim, 'juegos', salida);
end;
$$;

-- Empieza una partida: gasta 1 oportunidad del dia
create or replace function public.iniciar_minijuego(p_juego text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid    uuid := auth.uid();
  hoy    date := public.hoy_lima();
  cfg    jsonb;
  lim    int;
  usadas int;
  pid    bigint;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  -- bloquea al jugador: asi dos partidas a la vez no se cuelan por encima del limite
  perform 1 from public.jugadores where id = uid for update;
  if not found then
    raise exception 'Jugador no encontrado';
  end if;

  select valor into cfg from public.configuracion where clave = 'minijuegos';
  if cfg is null or (cfg -> 'juegos' -> p_juego) is null then
    raise exception 'Minijuego no valido';
  end if;
  lim := coalesce((cfg ->> 'limite_dia')::int, 20);

  select count(*) into usadas from public.minijuego_partidas
   where jugador_id = uid and dia = hoy and juego = p_juego;
  if usadas >= lim then
    raise exception 'Ya usaste tus % oportunidades de hoy en este minijuego. Vuelven mañana.', lim;
  end if;

  delete from public.minijuego_partidas where jugador_id = uid and dia < hoy - 14;

  insert into public.minijuego_partidas (jugador_id, juego, dia)
  values (uid, p_juego, hoy) returning id into pid;

  return jsonb_build_object(
    'partida', pid,
    'usadas', usadas + 1,
    'limite', lim,
    'restantes', lim - usadas - 1);
end;
$$;

-- Termina la partida y paga el premio segun el puntaje (0-100)
create or replace function public.terminar_minijuego(p_partida bigint, p_puntaje int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid        uuid := auth.uid();
  hoy        date := public.hoy_lima();
  p          public.minijuego_partidas%rowtype;
  cfg        jsonb;
  datos      jsonb;
  lim        int;
  max_m      int;
  min_seg    int;
  seg        numeric;
  pts        int;
  v_monedas  int;
  v_saldo    int;
  usadas     int;
  muy_rapido boolean;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  perform 1 from public.jugadores where id = uid for update;

  select * into p from public.minijuego_partidas where id = p_partida and jugador_id = uid;
  if not found then
    raise exception 'Partida no encontrada';
  end if;
  if p.fin is not null then
    raise exception 'Esta partida ya termino';
  end if;

  select valor into cfg from public.configuracion where clave = 'minijuegos';
  datos   := cfg -> 'juegos' -> p.juego;
  lim     := coalesce((cfg ->> 'limite_dia')::int, 20);
  max_m   := coalesce((datos ->> 'max_monedas')::int, 10);
  min_seg := coalesce((datos ->> 'min_seg')::int, 5);

  seg        := extract(epoch from (now() - p.inicio));
  muy_rapido := seg < min_seg;
  pts        := least(greatest(coalesce(p_puntaje, 0), 0), 100);
  if muy_rapido then
    pts := 0;
  end if;
  v_monedas := floor(max_m * pts / 100.0)::int;

  update public.minijuego_partidas
     set fin = now(), puntaje = pts, monedas = v_monedas
   where id = p.id;

  if v_monedas > 0 then
    perform public.premiar(uid, jsonb_build_object('monedas', v_monedas));
  end if;
  perform public.registrar_evento(uid, 'minijuego_jugado', 1);

  select monedas into v_saldo from public.jugadores where id = uid;
  select count(*) into usadas from public.minijuego_partidas
   where jugador_id = uid and dia = hoy and juego = p.juego;

  return jsonb_build_object(
    'juego', p.juego,
    'puntaje', pts,
    'monedas', v_monedas,
    'saldo_monedas', v_saldo,
    'muy_rapido', muy_rapido,
    'limite', lim,
    'restantes', greatest(lim - usadas, 0));
end;
$$;

-- 5. PERMISOS -----------------------------------------------------------------------------
revoke execute on function public.ver_minijuegos()                  from public, anon;
revoke execute on function public.iniciar_minijuego(text)           from public, anon;
revoke execute on function public.terminar_minijuego(bigint, int)   from public, anon;
grant  execute on function public.ver_minijuegos()                  to authenticated;
grant  execute on function public.iniciar_minijuego(text)           to authenticated;
grant  execute on function public.terminar_minijuego(bigint, int)   to authenticated;

commit;

notify pgrst, 'reload schema';

-- ============================================================================================
-- COMANDOS UTILES (no se ejecutan solos; copia la linea que necesites)
-- ============================================================================================
-- Cambiar el limite diario (por ejemplo a 30):
--   update public.configuracion set valor = jsonb_set(valor, '{limite_dia}', '30') where clave = 'minijuegos';
-- Cambiar el premio maximo de un juego (por ejemplo Memoria a 25 monedas):
--   update public.configuracion set valor = jsonb_set(valor, '{juegos,memoria,max_monedas}', '25') where clave = 'minijuegos';
-- PRUEBAS: devolverte las 20 oportunidades de hoy (solo las tuyas, cambia el codigo por tu ID):
--   delete from public.minijuego_partidas
--    where dia = public.hoy_lima() and jugador_id = (select id from public.jugadores where codigo = 'TU_ID');
