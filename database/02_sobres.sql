-- ALBUM BRAWL - Script 2: abrir sobres y pegar cartas
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez)

-- Control de sobres gratis por dia
alter table public.jugadores
  add column dia_sobres    date,
  add column sobres_usados int not null default 0;

-- Elige una rareza al azar segun las probabilidades de 'configuracion'.
-- Solo cuenta rarezas que tengan al menos una carta activa.
create or replace function public.elegir_rareza()
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  cfg   jsonb;
  tot   numeric;
  roll  numeric;
  acc   numeric := 0;
  r     record;
  ultima text;
begin
  select valor into cfg from public.configuracion where clave = 'probabilidades_sobre';

  select sum(e.value::numeric) into tot
  from jsonb_each_text(cfg) e
  where exists (select 1 from public.cartas c where c.rareza = e.key and c.activa);

  if tot is null then
    raise exception 'No hay cartas activas para los sobres';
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

-- Elige el valor de una carta de recurso (10, 20, 30, 50, 100, 200)
create or replace function public.elegir_valor()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
  cfg  jsonb;
  tot  numeric;
  roll numeric;
  acc  numeric := 0;
  i    int;
  n    int;
begin
  select valor into cfg from public.configuracion where clave = 'recurso_valores';
  select sum(x::numeric) into tot from jsonb_array_elements_text(cfg->'pesos') x;
  n := jsonb_array_length(cfg->'valores');
  roll := random() * tot;
  for i in 0 .. n - 1 loop
    acc := acc + (cfg->'pesos'->>i)::numeric;
    if roll < acc then
      return (cfg->'valores'->>i)::int;
    end if;
  end loop;
  return (cfg->'valores'->>(n - 1))::int;
end;
$$;

-- Abre un sobre: 2 brawlers + 1 carta de gemas + 1 carta de creditos.
-- p_pago: 'gratis' | 'creditos' | 'gemas'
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
  v_gemas     int;
  v_creditos  int;
  i           int;
  s_gemas     int;
  s_creditos  int;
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

  elsif p_pago = 'creditos' then
    if j.creditos < (precio->>'creditos')::int then
      raise exception 'No tienes suficientes creditos';
    end if;
    update public.jugadores set creditos = creditos - (precio->>'creditos')::int where id = uid;

  elsif p_pago = 'gemas' then
    if j.gemas < (precio->>'gemas')::int then
      raise exception 'No tienes suficientes gemas';
    end if;
    update public.jugadores set gemas = gemas - (precio->>'gemas')::int where id = uid;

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

  -- cartas de recurso (solo visuales: se suman al saldo)
  v_gemas    := public.elegir_valor();
  v_creditos := public.elegir_valor();

  update public.jugadores
     set gemas = gemas + v_gemas, creditos = creditos + v_creditos
   where id = uid
  returning gemas, creditos, sobres_usados, coalesce(dia_sobres = hoy, false)
       into s_gemas, s_creditos, s_usados, es_nueva;

  if not es_nueva then
    s_usados := 0;
  end if;

  return jsonb_build_object(
    'cartas', salida,
    'gemas', v_gemas,
    'creditos', v_creditos,
    'saldo_gemas', s_gemas,
    'saldo_creditos', s_creditos,
    'sobres_usados', s_usados);
end;
$$;

-- Pega una carta en el album
create or replace function public.pegar_carta(p_carta int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.inventario
     set pegada = true
   where jugador_id = auth.uid()
     and carta_id = p_carta
     and cantidad > 0
     and not pegada;
  if not found then
    raise exception 'No puedes pegar esa carta';
  end if;
end;
$$;

-- Permisos: solo usuarios con sesion pueden llamar a estas dos
revoke execute on function public.elegir_rareza()        from public, anon, authenticated;
revoke execute on function public.elegir_valor()         from public, anon, authenticated;
revoke execute on function public.abrir_sobre(text)      from public, anon;
revoke execute on function public.pegar_carta(int)       from public, anon;
grant  execute on function public.abrir_sobre(text)      to authenticated;
grant  execute on function public.pegar_carta(int)       to authenticated;
