-- ALBUM BRAWL - Script 13: cambia los minijuegos (quita "¿Quién es?" y agrega 4 juegos nuevos) y sube los premios
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 12).
-- Se puede ejecutar de nuevo sin romper nada, pero OJO: vuelve a dejar el premio y el limite en los valores de abajo.
--
-- Juegos:        memoria, reflejos, sigue (Sigue la carta), simon, atrapa (Atrapa sobres), calculo (Calculo rapido)
-- Limite:        20 oportunidades por dia y por juego (limite_dia)
-- Premio maximo: monedas que paga una partida perfecta (puntaje 100). Una partida normal paga la parte proporcional.
-- min_seg:       si una partida termina antes de esos segundos se considera trampa y no paga.
--
-- Premio maximo por partida:  Memoria 20 | Reflejos 12 | Sigue la carta 15 | Simon 15 | Atrapa sobres 15 | Calculo rapido 15
-- Para cambiar uno despues (ejemplo: Memoria a 25):
--   update public.configuracion set valor = jsonb_set(valor, '{juegos,memoria,max_monedas}', '25') where clave = 'minijuegos';

insert into public.configuracion (clave, valor) values
  ('minijuegos',
   '{"limite_dia":20,"juegos":{"memoria":{"max_monedas":20,"min_seg":8},"reflejos":{"max_monedas":12,"min_seg":6},"sigue":{"max_monedas":15,"min_seg":15},"simon":{"max_monedas":15,"min_seg":5},"atrapa":{"max_monedas":15,"min_seg":18},"calculo":{"max_monedas":15,"min_seg":8}}}')
on conflict (clave) do update set valor = excluded.valor;

notify pgrst, 'reload schema';
