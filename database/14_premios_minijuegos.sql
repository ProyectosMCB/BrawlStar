-- ALBUM BRAWL - Script 14: premios mas grandes en los minijuegos (monedas + 1 o 2 creditos por partida)
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 13).
-- Se puede ejecutar de nuevo sin romper nada, pero vuelve a dejar los premios en los valores de abajo.
--
-- Como se paga ahora una partida (puntaje 0-100):
--   * MONEDAS  = floor(max_monedas * puntaje / 100)           (antes el maximo era 12-20, ahora 60-100)
--   * CREDITOS = 0 si puntaje < 50 | 1 si puntaje >= 50 | 2 si puntaje >= 85
--   * Tope de creditos por dia entre TODOS los minijuegos: creditos_dia (30). Al llegar al tope
--     las partidas siguen pagando monedas, pero ya no creditos hasta medianoche (hora de Lima).
--
-- Todo se cambia sin tocar codigo (clave "minijuegos" de la tabla configuracion). Ejemplos al final.

begin;

alter table public.minijuego_partidas add column if not exists creditos int not null default 0;

insert into public.configuracion (clave, valor) values
  ('minijuegos',
   '{"limite_dia":20,"creditos_dia":30,"cred1":50,"cred2":85,"juegos":{
      "memoria":{"max_monedas":100,"min_seg":8},
      "reflejos":{"max_monedas":60,"min_seg":6},
      "sigue":{"max_monedas":80,"min_seg":15},
      "simon":{"max_monedas":80,"min_seg":5},
      "atrapa":{"max_monedas":80,"min_seg":18},
      "calculo":{"max_monedas":80,"min_seg":8}}}')
on conflict (clave) do update set valor = excluded.valor;

-- Oportunidades de hoy + lo que se puede ganar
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
  cred_hoy int;
  cred_tope int;
  salida jsonb := '[]'::jsonb;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select valor into cfg from public.configuracion where clave = 'minijuegos';
  if cfg is null then
    raise exception 'Los minijuegos no estan configurados';
  end if;
  lim       := coalesce((cfg ->> 'limite_dia')::int, 20);
  cred_tope := coalesce((cfg ->> 'creditos_dia')::int, 30);

  select coalesce(sum(creditos), 0) into cred_hoy from public.minijuego_partidas
   where jugador_id = uid and dia = hoy;

  for g in select key as juego, value as datos from jsonb_each(cfg -> 'juegos') order by key loop
    select count(*) into usadas from public.minijuego_partidas
     where jugador_id = uid and dia = hoy and juego = g.juego;
    salida := salida || jsonb_build_array(jsonb_build_object(
      'juego', g.juego,
      'usadas', usadas,
      'limite', lim,
      'restantes', greatest(lim - usadas, 0),
      'max_monedas', coalesce((g.datos ->> 'max_monedas')::int, 10),
      'max_creditos', 2));
  end loop;

  return jsonb_build_object('dia', hoy, 'limite', lim, 'juegos', salida,
    'creditos_hoy', cred_hoy, 'creditos_tope', cred_tope);
end;
$$;

-- Termina la partida y paga monedas + creditos segun el puntaje (0-100)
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
  v_creditos int := 0;
  cred_tope  int;
  cred_hoy   int;
  v_sal_m    int;
  v_sal_c    int;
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
  datos     := cfg -> 'juegos' -> p.juego;
  lim       := coalesce((cfg ->> 'limite_dia')::int, 20);
  max_m     := coalesce((datos ->> 'max_monedas')::int, 10);
  min_seg   := coalesce((datos ->> 'min_seg')::int, 5);
  cred_tope := coalesce((cfg ->> 'creditos_dia')::int, 30);

  seg        := extract(epoch from (now() - p.inicio));
  muy_rapido := seg < min_seg;
  pts        := least(greatest(coalesce(p_puntaje, 0), 0), 100);
  if muy_rapido then
    pts := 0;
  end if;
  v_monedas := floor(max_m * pts / 100.0)::int;

  -- creditos: 1 o 2 segun el puntaje, respetando el tope diario
  if pts >= coalesce((cfg ->> 'cred2')::int, 85) then
    v_creditos := 2;
  elsif pts >= coalesce((cfg ->> 'cred1')::int, 50) then
    v_creditos := 1;
  end if;
  select coalesce(sum(creditos), 0) into cred_hoy from public.minijuego_partidas
   where jugador_id = uid and dia = p.dia;
  v_creditos := least(v_creditos, greatest(cred_tope - cred_hoy, 0));

  update public.minijuego_partidas
     set fin = now(), puntaje = pts, monedas = v_monedas, creditos = v_creditos
   where id = p.id;

  if v_monedas > 0 or v_creditos > 0 then
    perform public.premiar(uid, jsonb_build_object('monedas', v_monedas, 'creditos', v_creditos));
  end if;
  perform public.registrar_evento(uid, 'minijuego_jugado', 1);

  select monedas, creditos into v_sal_m, v_sal_c from public.jugadores where id = uid;
  select count(*) into usadas from public.minijuego_partidas
   where jugador_id = uid and dia = hoy and juego = p.juego;

  return jsonb_build_object(
    'juego', p.juego,
    'puntaje', pts,
    'monedas', v_monedas,
    'creditos', v_creditos,
    'saldo_monedas', v_sal_m,
    'saldo_creditos', v_sal_c,
    'tope_creditos', (cred_hoy + v_creditos) >= cred_tope,
    'muy_rapido', muy_rapido,
    'limite', lim,
    'restantes', greatest(lim - usadas, 0));
end;
$$;

revoke execute on function public.ver_minijuegos()                from public, anon;
revoke execute on function public.terminar_minijuego(bigint, int) from public, anon;
grant  execute on function public.ver_minijuegos()                to authenticated;
grant  execute on function public.terminar_minijuego(bigint, int) to authenticated;

commit;

notify pgrst, 'reload schema';

-- ============================================================================================
-- COMANDOS UTILES (copia la linea que necesites)
-- ============================================================================================
-- Tope de creditos por dia (ejemplo 50):
--   update public.configuracion set valor = jsonb_set(valor, '{creditos_dia}', '50') where clave = 'minijuegos';
-- Puntaje minimo para 1 credito / para 2 creditos:
--   update public.configuracion set valor = jsonb_set(jsonb_set(valor, '{cred1}', '40'), '{cred2}', '80') where clave = 'minijuegos';
-- Premio maximo de monedas de un juego (ejemplo Memoria 150):
--   update public.configuracion set valor = jsonb_set(valor, '{juegos,memoria,max_monedas}', '150') where clave = 'minijuegos';
