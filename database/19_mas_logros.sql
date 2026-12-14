-- ALBUM BRAWL - Script 19: 24 logros nuevos (cartas, rarezas, figuras de evento, duelos, rachas) + arregla el logro de las Ultra
-- Pegar completo en Supabase > SQL Editor > Run (despues del script 18). Se puede ejecutar de nuevo sin romper nada.
-- No hace falta tocar la pagina: los logros nuevos aparecen solos en Perfil. Nadie pierde progreso.
--
-- Formato de un premio: {"creditos":10,"monedas":100,"sobres":1}

begin;

-- 1. NUEVOS CONTADORES (lo que puede medir un logro) ---------------------------------------------
-- Se agregan a los que ya existian: distintas, epicas, miticas, legendarias, figuras_evento, duelos_jugados, duelos_ganados.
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
  elsif p_contador = 'distintas' then
    select count(*) into v from public.inventario where jugador_id = uid and cantidad > 0;
  elsif p_contador in ('epicas', 'miticas', 'legendarias') then
    select count(*) into v from public.inventario i join public.cartas c on c.id = i.carta_id
     where i.jugador_id = uid and i.cantidad > 0
       and c.rareza = case p_contador when 'epicas' then 'epico' when 'miticas' then 'mitico' else 'legendario' end;
  elsif p_contador = 'figuras_evento' then
    select count(*) into v from public.inventario
     where jugador_id = uid and cantidad > 0 and carta_id between 113 and 127;
  elsif p_contador = 'duelos_jugados' then
    select count(*) into v from public.duelos where (a = uid or b = uid) and estado = 'terminado';
  elsif p_contador = 'duelos_ganados' then
    select count(*) into v from public.duelos where ganador = uid and estado = 'terminado';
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

-- 2. ARREGLO: "Las tres Ultra" contaba 2 Ultra + la carta de Tiempo limitado (son 3 cartas) pero el nombre confundia ----
update public.logros_def
   set titulo = 'Élite completa',
       descripcion = 'Consigue las 2 cartas Ultra y la de Tiempo limitado'
 where clave = 'ultra_3';

-- 3. LOGROS NUEVOS ----------------------------------------------------------------------------------
insert into public.logros_def (clave, titulo, descripcion, emoji, contador, meta, premio, orden) values
  -- cartas distintas
  ('distintas_25',  'Primeras 25',          'Consigue 25 cartas distintas',               '🃏', 'distintas',        25, '{"creditos":5}', 110),
  ('distintas_50',  'Medio camino',         'Consigue 50 cartas distintas',               '🃏', 'distintas',        50, '{"creditos":10}', 111),
  ('distintas_75',  'Gran colección',       'Consigue 75 cartas distintas',               '🃏', 'distintas',        75, '{"creditos":15,"sobres":1}', 112),
  ('distintas_100', 'Casi completo',        'Consigue 100 cartas distintas',              '🃏', 'distintas',       100, '{"creditos":30,"sobres":2}', 113),
  -- por rareza
  ('epicas_10',     'Épicas I',             'Consigue 10 cartas Épicas distintas',        '💜', 'epicas',           10, '{"creditos":8}', 120),
  ('epicas_30',     'Épicas completas',     'Consigue las 30 cartas Épicas',              '💜', 'epicas',           30, '{"creditos":40,"sobres":2}', 121),
  ('miticas_15',    'Míticas I',            'Consigue 15 cartas Míticas distintas',       '❤️', 'miticas',          15, '{"creditos":15}', 122),
  ('miticas_45',    'Míticas completas',    'Consigue las 45 cartas Míticas',             '❤️', 'miticas',          45, '{"creditos":60,"sobres":3}', 123),
  ('legendarias_5', 'Legendarias I',        'Consigue 5 cartas Legendarias distintas',    '🌟', 'legendarias',       5, '{"creditos":20}', 124),
  ('legendarias_15','Legendarias completas','Consigue las 15 cartas Legendarias',         '🌟', 'legendarias',      15, '{"creditos":80,"sobres":4}', 125),
  -- figuras de evento (las ganas en el evento del dia 30)
  ('eventos_1',     'Primera figura de evento', 'Gana tu primera figura en el evento del día 30', '🎉', 'figuras_evento',  1, '{"creditos":10}', 130),
  ('eventos_5',     'Fiel a los eventos',   'Gana 5 figuras de evento',                   '🎉', 'figuras_evento',    5, '{"creditos":30}', 131),
  ('eventos_10',    'Cazador de eventos',   'Gana 10 figuras de evento',                  '🎉', 'figuras_evento',   10, '{"creditos":60,"sobres":2}', 132),
  ('eventos_15',    'Coleccionista de eventos', 'Gana las 15 figuras de evento',          '🏅', 'figuras_evento',   15, '{"creditos":150,"sobres":5}', 133),
  -- duelos con tu pareja
  ('duelos_1',      'Primer duelo',         'Termina un duelo con tu pareja',             '⚔️', 'duelos_jugados',    1, '{"creditos":3}', 140),
  ('duelos_10',     'Duelista',             'Termina 10 duelos con tu pareja',            '⚔️', 'duelos_jugados',   10, '{"creditos":10}', 141),
  ('duelos_50',     'Veteranos',            'Termina 50 duelos con tu pareja',            '⚔️', 'duelos_jugados',   50, '{"creditos":30,"sobres":1}', 142),
  ('duelos_g1',     'Primera victoria',     'Gana un duelo a tu pareja',                  '🏆', 'duelos_ganados',    1, '{"creditos":5}', 143),
  ('duelos_g10',    'Ganador',              'Gana 10 duelos a tu pareja',                 '🏆', 'duelos_ganados',   10, '{"creditos":15}', 144),
  ('duelos_g25',    'Campeón de la pareja', 'Gana 25 duelos a tu pareja',                 '🏆', 'duelos_ganados',   25, '{"creditos":40,"sobres":2}', 145),
  -- dias de racha reclamados en total (aunque se haya roto la racha)
  ('rachatot_30',   'Un mes reclamando',    'Reclama la racha 30 días en total',          '📅', 'racha_reclamada',  30, '{"creditos":10}', 150),
  ('rachatot_100',  'Cien días reclamados', 'Reclama la racha 100 días en total',         '📅', 'racha_reclamada', 100, '{"creditos":30,"sobres":1}', 151),
  ('rachatot_365',  'Un año contigo',       'Reclama la racha 365 días en total',         '💞', 'racha_reclamada', 365, '{"creditos":150,"sobres":5}', 152),
  -- misiones
  ('misiones_250',  'Incansable',           'Reclama 250 misiones',                       '✅', 'mision_reclamada', 250, '{"creditos":40,"sobres":2}', 102)
on conflict (clave) do update
  set titulo = excluded.titulo, descripcion = excluded.descripcion, emoji = excluded.emoji,
      contador = excluded.contador, meta = excluded.meta, premio = excluded.premio, orden = excluded.orden;

commit;

notify pgrst, 'reload schema';

-- ============================================================================================
-- COMANDOS UTILES
-- ============================================================================================
-- Cambiar el premio de un logro:   update public.logros_def set premio = '{"creditos":10}' where clave = 'duelos_g10';
-- Cambiar lo que hay que lograr:   update public.logros_def set meta = 20 where clave = 'duelos_g10';
-- Quitar un logro:                 delete from public.logros_def where clave = 'duelos_g10';
-- Lo que puede medir un logro (columna "contador"): sobre_abierto, pegadas, hojas, ultras, distintas, epicas, miticas,
--   legendarias, figuras_evento, duelos_jugados, duelos_ganados, intercambio, carta_vendida, carta_comprada,
--   minijuego_jugado, mision_reclamada, racha_reclamada, racha_max.
