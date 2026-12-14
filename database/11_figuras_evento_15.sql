-- ALBUM BRAWL - Script 11: las 15 figuras (113-127) se ganan en el evento, una por mes
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 10)
-- Solo cambia la lista de figuras del evento. Cada evento (dia 30) da la primera figura de la lista que el jugador aun no tiene.

update public.configuracion
   set valor = '[113,114,115,116,117,118,119,120,121,122,123,124,125,126,127]'::jsonb
 where clave = 'evento_cartas';

insert into public.configuracion (clave, valor)
values ('evento_cartas', '[113,114,115,116,117,118,119,120,121,122,123,124,125,126,127]')
on conflict (clave) do nothing;
