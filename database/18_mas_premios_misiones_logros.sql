-- ALBUM BRAWL - Script 18: mejores premios de racha, mas misiones y mas logros (solo datos, no cambia codigo)
-- Pegar completo en Supabase > SQL Editor > Run (despues del script 17).
-- Se puede ejecutar de nuevo: vuelve a dejar estos valores (si cambiaste un premio a mano, vuelve a este).
-- Nadie pierde progreso: las rachas, misiones y logros que ya tienen los jugadores se conservan.
--
-- Formato de un premio: {"monedas":100,"creditos":5,"sobres":1}   (puedes poner solo lo que quieras)

begin;

-- 1. RACHA: premios de los 7 dias del ciclo (suben un poco; el dia 7 sigue siendo el mejor) ------
--    Antes: 30 / 50 / 80+1 / 100 / 150+2 / 200 / 1 sobre+5 creditos
update public.configuracion
   set valor = '[
     {"monedas":40},
     {"monedas":70},
     {"monedas":100,"creditos":1},
     {"monedas":130},
     {"monedas":180,"creditos":3},
     {"monedas":250},
     {"sobres":1,"creditos":8,"monedas":100}]'::jsonb
 where clave = 'racha_premios';

-- 2. MISIONES NUEVAS (cada dia salen 3 diarias al azar y cada semana 3 semanales entre todas las activas) ---
insert into public.misiones_def (clave, tipo, titulo, evento, meta, premio) values
  -- diarias
  ('d_sobre2',    'diaria',  'Abre 2 sobres',                 'sobre_abierto',    2, '{"monedas":70}'),
  ('d_pegar2',    'diaria',  'Pega 2 cartas en el álbum',     'carta_pegada',     2, '{"monedas":50}'),
  ('d_vender1',   'diaria',  'Vende 1 repetida',              'carta_vendida',    1, '{"monedas":30}'),
  ('d_vender4',   'diaria',  'Vende 4 repetidas',             'carta_vendida',    4, '{"monedas":90,"creditos":1}'),
  ('d_juegos5',   'diaria',  'Juega 5 minijuegos',            'minijuego_jugado', 5, '{"monedas":90,"creditos":1}'),
  ('d_misiones2', 'diaria',  'Reclama 2 misiones',            'mision_reclamada', 2, '{"monedas":60}'),
  -- semanales
  ('s_sobre8',    'semanal', 'Abre 8 sobres',                 'sobre_abierto',    8, '{"creditos":5,"monedas":120}'),
  ('s_pegar10',   'semanal', 'Pega 10 cartas en el álbum',    'carta_pegada',    10, '{"creditos":5,"monedas":100}'),
  ('s_vender5',   'semanal', 'Vende 5 repetidas',             'carta_vendida',    5, '{"monedas":150,"creditos":1}'),
  ('s_juegos15',  'semanal', 'Juega 15 minijuegos',           'minijuego_jugado',15, '{"creditos":4,"monedas":100}'),
  ('s_racha7',    'semanal', 'Reclama la racha los 7 días',   'racha_reclamada',  7, '{"creditos":10,"sobres":1}'),
  ('s_comprar3',  'semanal', 'Compra 3 cartas en la tienda',  'carta_comprada',   3, '{"creditos":4,"monedas":100}')
on conflict (clave) do update
  set titulo = excluded.titulo, evento = excluded.evento, meta = excluded.meta, premio = excluded.premio;

-- 3. LOGROS NUEVOS ------------------------------------------------------------------------------
-- (se reordenan algunos para que sigan en orden de menor a mayor en la pantalla de Perfil)
update public.logros_def set orden = 24 where clave = 'pegadas_112';   -- Album completo, siempre al final de su grupo
update public.logros_def set orden = 32 where clave = 'hojas_5';
update public.logros_def set orden = 72 where clave = 'racha_30';
update public.logros_def set orden = 92 where clave = 'juegos_200';

insert into public.logros_def (clave, titulo, descripcion, emoji, contador, meta, premio, orden) values
  -- sobres
  ('sobres_250',   'Abridor de élite',     'Abre 250 sobres',                    '📦', 'sobre_abierto',    250, '{"creditos":40,"sobres":3}', 13),
  ('sobres_500',   'Rey de los sobres',    'Abre 500 sobres',                    '🎁', 'sobre_abierto',    500, '{"creditos":80,"sobres":5}', 14),
  -- album
  ('pegadas_90',   'Coleccionista IV',     'Pega 90 cartas en el álbum',         '📖', 'pegadas',           90, '{"creditos":25,"sobres":2}', 23),
  ('hojas_3',      'Tres hojas',           'Completa 3 hojas',                   '📄', 'hojas',              3, '{"creditos":8}', 31),
  ('hojas_10',     'Diez hojas',           'Completa 10 hojas',                  '📄', 'hojas',             10, '{"creditos":30,"sobres":2}', 33),
  ('hojas_15',     'Todas las hojas',      'Completa las 15 hojas del álbum',    '🏅', 'hojas',             15, '{"creditos":80,"sobres":5}', 34),
  ('ultra_3',      'Las tres Ultra',       'Consigue las 3 cartas Ultra y Limitada', '🌟', 'ultras',         3, '{"creditos":25}', 41),
  -- intercambios, ventas y tienda
  ('trueque_25',   'Gran comerciante',     'Haz 25 intercambios',                '🔁', 'intercambio',       25, '{"creditos":20,"sobres":2}', 52),
  ('ventas_100',   'Gran vendedor',        'Vende 100 cartas repetidas',         '💰', 'carta_vendida',    100, '{"creditos":15,"sobres":1}', 82),
  ('tienda_50',    'Mejor cliente',        'Compra 50 cartas en la tienda',      '🛒', 'carta_comprada',    50, '{"creditos":15,"sobres":1}', 83),
  -- racha
  ('racha_14',     'Dos semanas seguidas', 'Llega a una racha de 14 días',       '🔥', 'racha_max',         14, '{"creditos":15,"sobres":1}', 71),
  ('racha_60',     'Constancia total',     'Llega a una racha de 60 días',       '🔥', 'racha_max',         60, '{"creditos":60,"sobres":3}', 73),
  ('racha_100',    'Leyenda de la racha',  'Llega a una racha de 100 días',      '🔥', 'racha_max',        100, '{"creditos":120,"sobres":6}', 74),
  -- minijuegos
  ('juegos_100',   'Jugón',                'Juega 100 minijuegos',               '🎮', 'minijuego_jugado', 100, '{"creditos":6}', 91),
  ('juegos_500',   'Leyenda de minijuegos','Juega 500 minijuegos',               '🕹️', 'minijuego_jugado', 500, '{"creditos":30,"sobres":2}', 93),
  -- misiones
  ('misiones_25',  'Cumplidor',            'Reclama 25 misiones',                '✅', 'mision_reclamada',  25, '{"creditos":5}', 100),
  ('misiones_100', 'Misionero',            'Reclama 100 misiones',               '✅', 'mision_reclamada', 100, '{"creditos":20,"sobres":1}', 101)
on conflict (clave) do update
  set titulo = excluded.titulo, descripcion = excluded.descripcion, emoji = excluded.emoji,
      contador = excluded.contador, meta = excluded.meta, premio = excluded.premio, orden = excluded.orden;

commit;

notify pgrst, 'reload schema';

-- ============================================================================================
-- COMANDOS UTILES
-- ============================================================================================
-- Ver los premios de la racha:        select jsonb_pretty(valor) from public.configuracion where clave = 'racha_premios';
-- Cambiar el premio de una mision:    update public.misiones_def set premio = '{"monedas":100}' where clave = 'd_sobre2';
-- Apagar una mision (no sale mas):    update public.misiones_def set activa = false where clave = 'd_vender4';
-- Cambiar el premio de un logro:      update public.logros_def set premio = '{"creditos":10}' where clave = 'racha_14';
