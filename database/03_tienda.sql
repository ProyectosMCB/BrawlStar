-- ALBUM BRAWL - Script 3: tienda (3 cartas por hora), vender repetidas, cambiar gemas
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez)

-- Configuracion nueva (editable despues sin tocar codigo)
insert into public.configuracion (clave, valor) values
  ('tienda_secciones',
   '{"baja":{"especial":60,"superespecial":40},"media":{"epico":70,"mitico":30},"alta":{"legendario":85,"ultra":10,"limitada":5}}'),
  ('precio_venta',
   '{"inicial":5,"especial":10,"superespecial":15,"epico":30,"mitico":60,"legendario":120,"ultra":240,"limitada":240}'),
  ('cambio_gemas', '{"gemas":20,"creditos":100}')
on conflict (clave) do update set valor = excluded.valor;

-- Lo que le toca a cada jugador en la tienda, hora por hora
create table public.tienda_jugador (
  jugador_id uuid not null references public.jugadores(id) on delete cascade,
  hora       timestamptz not null,
  slot       smallint not null check (slot between 1 and 3),
  carta_id   int references public.cartas(id),     -- null = sin stock en esa seccion
  comprada   boolean not null default false,
  primary key (jugador_id, hora, slot)
);
alter table public.tienda_jugador enable row level security;
create policy "ver mi tienda" on public.tienda_jugador
  for select to authenticated using (jugador_id = (select auth.uid()));
grant select on public.tienda_jugador to authenticated;

-- Elige una rareza segun un reparto de pesos, solo entre rarezas con cartas activas
create or replace function public.elegir_rareza_de(cfg jsonb)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  tot numeric;
  roll numeric;
  acc numeric := 0;
  r record;
  ultima text;
begin
  select sum(e.value::numeric) into tot
  from jsonb_each_text(cfg) e
  where exists (select 1 from public.cartas c where c.rareza = e.key and c.activa);

  if tot is null then
    return null;
  end if;

  roll := random() * tot;
  for r in
    select e.key as rareza, e.value::numeric as p
    from jsonb_each_text(cfg) e
    where exists (select 1 from public.cartas c where c.rareza = e.key and c.activa)
    order by e.key
  loop
    ultima := r.rareza;
    acc := acc + r.p;
    if roll < acc then
      return r.rareza;
    end if;
  end loop;
  return ultima;
end;
$$;

-- Devuelve la tienda de esta hora (la crea la primera vez que la pides)
create or replace function public.ver_tienda()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid     uuid := auth.uid();
  h       timestamptz := date_trunc('hour', now());
  secs    jsonb;
  precios jsonb;
  nombres text[] := array['baja', 'media', 'alta'];
  s       int;
  rz      text;
  cid     int;
  salida  jsonb := '[]'::jsonb;
  f       record;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  perform 1 from public.jugadores where id = uid for update;
  if not found then
    raise exception 'Jugador no encontrado';
  end if;

  if not exists (select 1 from public.tienda_jugador where jugador_id = uid and hora = h) then
    delete from public.tienda_jugador where jugador_id = uid and hora < h;
    select valor into secs from public.configuracion where clave = 'tienda_secciones';
    for s in 1 .. 3 loop
      rz := public.elegir_rareza_de(secs -> nombres[s]);
      cid := null;
      if rz is not null then
        select id into cid from public.cartas where rareza = rz and activa order by random() limit 1;
      end if;
      insert into public.tienda_jugador (jugador_id, hora, slot, carta_id) values (uid, h, s, cid);
    end loop;
  end if;

  select valor into precios from public.configuracion where clave = 'precio_tienda';

  for f in
    select t.slot, t.comprada, c.id, c.nombre, c.rareza, c.archivo
    from public.tienda_jugador t
    left join public.cartas c on c.id = t.carta_id
    where t.jugador_id = uid and t.hora = h
    order by t.slot
  loop
    salida := salida || jsonb_build_array(jsonb_build_object(
      'slot', f.slot,
      'seccion', nombres[f.slot],
      'comprada', f.comprada,
      'precio', case when f.id is null then null else (precios ->> f.rareza)::int end,
      'carta', case when f.id is null then null else jsonb_build_object(
                 'id', f.id, 'nombre', f.nombre, 'rareza', f.rareza, 'archivo', f.archivo) end));
  end loop;

  return jsonb_build_object('hora', h, 'siguiente', h + interval '1 hour', 'ofertas', salida);
end;
$$;

-- Comprar una carta de la tienda con gemas (1 vez por hora cada una)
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
  s_gemas  int;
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
  if j.gemas < precio then
    raise exception 'No tienes suficientes gemas';
  end if;

  update public.jugadores set gemas = gemas - precio where id = uid returning gemas into s_gemas;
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
    'saldo_gemas', s_gemas);
end;
$$;

-- Vender repetidas por creditos (siempre te quedas con 1 copia)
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
  s_cred  int;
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
  update public.jugadores set creditos = creditos + precio * p_cantidad
   where id = uid returning creditos into s_cred;

  return jsonb_build_object('ganado', precio * p_cantidad, 'saldo_creditos', s_cred);
end;
$$;

-- Cambiar gemas por creditos (20 gemas = 100 creditos, por paquetes)
create or replace function public.cambiar_gemas(p_paquetes int default 1)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid     uuid := auth.uid();
  cfg     jsonb;
  j       public.jugadores%rowtype;
  costo   int;
  gana    int;
  s_gemas int;
  s_cred  int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_paquetes is null or p_paquetes < 1 or p_paquetes > 100 then
    raise exception 'Cantidad no valida';
  end if;

  select * into j from public.jugadores where id = uid for update;
  select valor into cfg from public.configuracion where clave = 'cambio_gemas';
  costo := (cfg ->> 'gemas')::int * p_paquetes;
  gana  := (cfg ->> 'creditos')::int * p_paquetes;

  if j.gemas < costo then
    raise exception 'No tienes suficientes gemas';
  end if;

  update public.jugadores set gemas = gemas - costo, creditos = creditos + gana
   where id = uid returning gemas, creditos into s_gemas, s_cred;

  return jsonb_build_object('saldo_gemas', s_gemas, 'saldo_creditos', s_cred);
end;
$$;

-- Permisos
revoke execute on function public.elegir_rareza_de(jsonb)     from public, anon, authenticated;
revoke execute on function public.ver_tienda()                from public, anon;
revoke execute on function public.comprar_carta(int)          from public, anon;
revoke execute on function public.vender_carta(int, int)      from public, anon;
revoke execute on function public.cambiar_gemas(int)          from public, anon;
grant  execute on function public.ver_tienda()                to authenticated;
grant  execute on function public.comprar_carta(int)          to authenticated;
grant  execute on function public.vender_carta(int, int)      to authenticated;
grant  execute on function public.cambiar_gemas(int)          to authenticated;

-- Que Supabase reconozca las funciones nuevas
notify pgrst, 'reload schema';
