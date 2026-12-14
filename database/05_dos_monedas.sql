-- ALBUM BRAWL - Script 5: solo dos monedas -> CREDITOS (las premium, antes "gemas") y MONEDAS (las comunes, antes "creditos")
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 4)
-- Tus saldos se conservan: lo que tenias en gemas pasa a creditos, y lo que tenias en creditos pasa a monedas.
-- (La columna "monedas" que creo el script 4 se borra: solo tenia monedas de prueba obtenidas por cambio.)

begin;

-- 1. COLUMNAS -------------------------------------------------------------
alter table public.jugadores drop column if exists monedas;
alter table public.jugadores rename column creditos to monedas;   -- antes creditos
alter table public.jugadores rename column gemas    to creditos;  -- antes gemas

-- 2. CONFIGURACION --------------------------------------------------------
insert into public.configuracion (clave, valor) values
  ('precio_sobre',    '{"monedas":300,"creditos":60}'),
  ('cambio_creditos', '{"creditos":20,"monedas":100}')
on conflict (clave) do update set valor = excluded.valor;
delete from public.configuracion where clave in ('cambio_gemas', 'cambio_monedas');

-- 3. FUNCIONES ------------------------------------------------------------
drop function if exists public.cambiar_gemas_a(text, int);

-- Cambiar creditos por monedas (por paquetes)
create or replace function public.cambiar_creditos(p_paquetes int default 1)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid    uuid := auth.uid();
  cfg    jsonb;
  j      public.jugadores%rowtype;
  costo  int;
  gana   int;
  s_cred int;
  s_mon  int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_paquetes is null or p_paquetes < 1 or p_paquetes > 100 then
    raise exception 'Cantidad no valida';
  end if;

  select * into j from public.jugadores where id = uid for update;
  select valor into cfg from public.configuracion where clave = 'cambio_creditos';
  costo := (cfg ->> 'creditos')::int * p_paquetes;
  gana  := (cfg ->> 'monedas')::int * p_paquetes;

  if j.creditos < costo then
    raise exception 'No tienes suficientes creditos';
  end if;

  update public.jugadores set creditos = creditos - costo, monedas = monedas + gana
   where id = uid returning creditos, monedas into s_cred, s_mon;

  return jsonb_build_object('saldo_creditos', s_cred, 'saldo_monedas', s_mon);
end;
$$;

-- Abrir sobre. p_pago: 'gratis' | 'monedas' | 'creditos'
create or replace function public.abrir_sobre(p_pago text default 'gratis')
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid         uuid := auth.uid();
  j           public.jugadores%rowtype;
  hoy         date := (now() at time zone 'America/Lima')::date;
  precio      jsonb;
  gratis_max  int;
  salida      jsonb := '[]'::jsonb;
  rz          text;
  cid         int;
  es_nueva    boolean;
  c           public.cartas%rowtype;
  v_creditos  int;
  v_monedas   int;
  i           int;
  s_creditos  int;
  s_monedas   int;
  s_usados    int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into j from public.jugadores where id = uid for update;
  if not found then
    raise exception 'Jugador no encontrado';
  end if;

  select (valor #>> '{}')::int into gratis_max from public.configuracion where clave = 'sobres_gratis_dia';
  select valor into precio from public.configuracion where clave = 'precio_sobre';

  if p_pago = 'gratis' then
    if j.dia_sobres is distinct from hoy then
      j.sobres_usados := 0;
    end if;
    if j.sobres_usados >= gratis_max then
      raise exception 'Ya abriste tus sobres gratis de hoy';
    end if;
    update public.jugadores
       set dia_sobres = hoy, sobres_usados = j.sobres_usados + 1
     where id = uid;

  elsif p_pago = 'monedas' then
    if j.monedas < (precio->>'monedas')::int then
      raise exception 'No tienes suficientes monedas';
    end if;
    update public.jugadores set monedas = monedas - (precio->>'monedas')::int where id = uid;

  elsif p_pago = 'creditos' then
    if j.creditos < (precio->>'creditos')::int then
      raise exception 'No tienes suficientes creditos';
    end if;
    update public.jugadores set creditos = creditos - (precio->>'creditos')::int where id = uid;

  else
    raise exception 'Forma de pago no valida';
  end if;

  -- 2 brawlers
  for i in 1 .. 2 loop
    rz := public.elegir_rareza();
    select id into cid from public.cartas where rareza = rz and activa order by random() limit 1;

    insert into public.inventario (jugador_id, carta_id, cantidad)
    values (uid, cid, 1)
    on conflict (jugador_id, carta_id)
    do update set cantidad = public.inventario.cantidad + 1
    returning (cantidad = 1) into es_nueva;

    select * into c from public.cartas where id = cid;
    salida := salida || jsonb_build_array(jsonb_build_object(
      'id', c.id, 'nombre', c.nombre, 'rareza', c.rareza,
      'archivo', c.archivo, 'nueva', es_nueva));
  end loop;

  -- cartas de recurso (se suman al saldo)
  v_creditos := public.elegir_valor();
  v_monedas  := public.elegir_valor();

  update public.jugadores
     set creditos = creditos + v_creditos, monedas = monedas + v_monedas
   where id = uid
  returning creditos, monedas, sobres_usados, coalesce(dia_sobres = hoy, false)
       into s_creditos, s_monedas, s_usados, es_nueva;

  if not es_nueva then
    s_usados := 0;
  end if;

  return jsonb_build_object(
    'cartas', salida,
    'creditos', v_creditos,
    'monedas', v_monedas,
    'saldo_creditos', s_creditos,
    'saldo_monedas', s_monedas,
    'sobres_usados', s_usados);
end;
$$;

-- Comprar carta de la tienda (se paga en CREDITOS)
create or replace function public.comprar_carta(p_slot int)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid      uuid := auth.uid();
  h        timestamptz := date_trunc('hour', now());
  j        public.jugadores%rowtype;
  t        public.tienda_jugador%rowtype;
  c        public.cartas%rowtype;
  precio   int;
  es_nueva boolean;
  s_cred   int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into j from public.jugadores where id = uid for update;
  if not found then
    raise exception 'Jugador no encontrado';
  end if;

  select * into t from public.tienda_jugador where jugador_id = uid and hora = h and slot = p_slot;
  if not found or t.carta_id is null then
    raise exception 'Esa carta no esta disponible';
  end if;
  if t.comprada then
    raise exception 'Ya compraste esa carta en esta hora';
  end if;

  select * into c from public.cartas where id = t.carta_id;
  select (valor ->> c.rareza)::int into precio from public.configuracion where clave = 'precio_tienda';
  if precio is null then
    raise exception 'Esta carta no tiene precio';
  end if;
  if j.creditos < precio then
    raise exception 'No tienes suficientes creditos';
  end if;

  update public.jugadores set creditos = creditos - precio where id = uid returning creditos into s_cred;
  update public.tienda_jugador set comprada = true
   where jugador_id = uid and hora = h and slot = p_slot;

  insert into public.inventario (jugador_id, carta_id, cantidad)
  values (uid, c.id, 1)
  on conflict (jugador_id, carta_id)
  do update set cantidad = public.inventario.cantidad + 1
  returning (cantidad = 1) into es_nueva;

  return jsonb_build_object(
    'carta', jsonb_build_object('id', c.id, 'nombre', c.nombre, 'rareza', c.rareza,
                                'archivo', c.archivo, 'nueva', es_nueva),
    'precio', precio,
    'saldo_creditos', s_cred);
end;
$$;

-- Vender repetidas (se cobra en MONEDAS; siempre te quedas con 1 copia)
create or replace function public.vender_carta(p_carta int, p_cantidad int default 1)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid     uuid := auth.uid();
  inv     public.inventario%rowtype;
  rz      text;
  precio  int;
  s_mon   int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_cantidad is null or p_cantidad < 1 then
    raise exception 'Cantidad no valida';
  end if;

  perform 1 from public.jugadores where id = uid for update;

  select * into inv from public.inventario where jugador_id = uid and carta_id = p_carta;
  if not found or inv.cantidad - 1 < p_cantidad then
    raise exception 'Solo puedes vender cartas repetidas';
  end if;

  select rareza into rz from public.cartas where id = p_carta;
  select (valor ->> rz)::int into precio from public.configuracion where clave = 'precio_venta';
  if precio is null then
    raise exception 'Esta carta no se puede vender';
  end if;

  update public.inventario set cantidad = cantidad - p_cantidad
   where jugador_id = uid and carta_id = p_carta;
  update public.jugadores set monedas = monedas + precio * p_cantidad
   where id = uid returning monedas into s_mon;

  return jsonb_build_object('ganado', precio * p_cantidad, 'saldo_monedas', s_mon);
end;
$$;

-- 4. PERMISOS -------------------------------------------------------------
revoke execute on function public.cambiar_creditos(int) from public, anon;
grant  execute on function public.cambiar_creditos(int) to authenticated;

commit;

notify pgrst, 'reload schema';
