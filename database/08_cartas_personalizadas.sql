-- ALBUM BRAWL - Script 8: cartas personalizadas (numero 113 en adelante)
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 7)
--
-- Las cartas personalizadas NO salen en sobres ni en la tienda (solo salen las rarezas de la configuracion).
-- Tampoco se pueden vender. Las regalas tu con un INSERT (ver el ejemplo al final) y aparecen en el album
-- como hojas de "Edicion especial" solo cuando el jugador ya tiene una de ellas.

begin;

-- 1. Nueva rareza permitida
alter table public.cartas drop constraint if exists cartas_rareza_check;
alter table public.cartas add constraint cartas_rareza_check
  check (rareza in ('inicial','especial','superespecial','epico','mitico','legendario','ultra','limitada','personalizada'));

-- 2. Los logros y estadisticas cuentan solo las 112 cartas base
--    (asi "Album completo" y "Hojas completas" no se alteran por las cartas extra)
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
    select count(*) into v from public.inventario where jugador_id = uid and pegada and carta_id <= 112;
  elsif p_contador = 'hojas' then
    -- hoja 0: carta 1 | hojas 1..12: de 9 cartas (2-109) | hoja 13: cartas 110-112
    select count(*) into v from (
      select pg from (
        select case when carta_id = 1 then 0 when carta_id <= 109 then (carta_id - 2) / 9 + 1 else 13 end as pg
        from public.inventario where jugador_id = uid and pegada and carta_id <= 112
      ) x group by pg
      having count(*) = case when pg = 0 then 1 when pg = 13 then 3 else 9 end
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

commit;

-- 3. EJEMPLO (no se ejecuta solo): agregar una carta personalizada y regalarla.
--    Descomenta, cambia los datos y ejecuta cuando quieras.
--
-- insert into public.cartas (id, rareza, nombre, archivo) values
--   (113, 'personalizada', 'Nombre de la carta', '113_CP_nombre.webp');
--
-- insert into public.inventario (jugador_id, carta_id, cantidad)
-- select id, 113, 1 from public.jugadores where codigo = 'ID_DEL_JUGADOR'
-- on conflict (jugador_id, carta_id) do update set cantidad = public.inventario.cantidad + 1;

notify pgrst, 'reload schema';
