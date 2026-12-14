-- ALBUM BRAWL - Script 6 (OPCIONAL): ejecutalo SOLO cuando ya hayas convertido las imagenes de img/cartas a .webp
-- Cambia la extension .png por .webp en el nombre de archivo de cada carta.
update public.cartas set archivo = regexp_replace(archivo, '\.png$', '.webp') where archivo like '%.png';
