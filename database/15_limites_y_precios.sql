-- ALBUM BRAWL - Script 15: menos oportunidades en minijuegos, 2 sobres gratis al dia y sobres mas caros
-- Pegar completo en Supabase > SQL Editor > Run. Se puede ejecutar de nuevo sin romper nada.
--
-- Valores que deja este script (cambialos aqui abajo y vuelve a ejecutar, o usa los comandos del final):
--   Oportunidades por minijuego y dia ...... 10   (antes 20)
--   Sobres gratis por dia .................. 2    (antes 3)
--   Precio de 1 sobre en la tienda ......... 500 monedas (antes 300)
--   Lote de 5 sobres ....................... 2250 monedas (10% de descuento)
--   Lote de 10 sobres ...................... 4250 monedas (15% de descuento)

update public.configuracion set valor = jsonb_set(valor, '{limite_dia}', '5') where clave = 'minijuegos';

update public.configuracion set valor = '2'::jsonb where clave = 'sobres_gratis_dia';

update public.configuracion set valor = '{"monedas":500}'::jsonb where clave = 'precio_sobre';

update public.configuracion
   set valor = '[{"n":5,"monedas":2250},{"n":10,"monedas":4250}]'::jsonb
 where clave = 'lotes_sobre';

notify pgrst, 'reload schema';

-- ============================================================================================
-- COMANDOS UTILES
-- ============================================================================================
-- Oportunidades por juego (ejemplo 5):
--   update public.configuracion set valor = jsonb_set(valor, '{limite_dia}', '5') where clave = 'minijuegos';
-- Sobres gratis al dia (ejemplo 2):
--   update public.configuracion set valor = '2'::jsonb where clave = 'sobres_gratis_dia';
-- Precio de un sobre (ejemplo 600):
--   update public.configuracion set valor = '{"monedas":600}'::jsonb where clave = 'precio_sobre';
