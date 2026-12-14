-- ALBUM BRAWL - Script 4: monedas, cambio de gemas (creditos o monedas), amigos e intercambio
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez)

-- 1. MONEDAS (tercer saldo) y cambio de gemas -----------------------------
alter table public.jugadores
  add column if not exists monedas int not null default 0 check (monedas >= 0);

insert into public.configuracion (clave, valor) values
  ('cambio_gemas',  '{"gemas":20,"creditos":100}'),
  ('cambio_monedas','{"gemas":10,"monedas":50}')
on conflict (clave) do update set valor = excluded.valor;

-- Reemplaza a cambiar_gemas(int): ahora se elige el destino
drop function if exists public.cambiar_gemas(int);

create or replace function public.cambiar_gemas_a(p_destino text, p_paquetes int default 1)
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
  s_mon   int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_paquetes is null or p_paquetes < 1 or p_paquetes > 100 then
    raise exception 'Cantidad no valida';
  end if;
  if p_destino not in ('creditos', 'monedas') then
    raise exception 'Destino no valido';
  end if;

  select * into j from public.jugadores where id = uid for update;
  select valor into cfg from public.configuracion
   where clave = case when p_destino = 'creditos' then 'cambio_gemas' else 'cambio_monedas' end;
  if cfg is null then
    raise exception 'Este cambio no esta disponible';
  end if;

  costo := (cfg ->> 'gemas')::int * p_paquetes;
  gana  := (cfg ->> p_destino)::int * p_paquetes;

  if j.gemas < costo then
    raise exception 'No tienes suficientes gemas';
  end if;

  if p_destino = 'creditos' then
    update public.jugadores set gemas = gemas - costo, creditos = creditos + gana
     where id = uid returning gemas, creditos, monedas into s_gemas, s_cred, s_mon;
  else
    update public.jugadores set gemas = gemas - costo, monedas = monedas + gana
     where id = uid returning gemas, creditos, monedas into s_gemas, s_cred, s_mon;
  end if;

  return jsonb_build_object('saldo_gemas', s_gemas, 'saldo_creditos', s_cred, 'saldo_monedas', s_mon);
end;
$$;

-- 2. AMISTADES -------------------------------------------------------------
create table public.amistades (
  id        bigint generated always as identity primary key,
  de        uuid not null references public.jugadores(id) on delete cascade,
  para      uuid not null references public.jugadores(id) on delete cascade,
  estado    text not null default 'pendiente' check (estado in ('pendiente', 'aceptada')),
  creado_en timestamptz not null default now(),
  check (de <> para)
);
-- una sola relacion por pareja, sin importar quien la envio
create unique index amistades_pareja on public.amistades (least(de, para), greatest(de, para));
create index amistades_para on public.amistades (para);

-- 3. INTERCAMBIOS (solo cartas repetidas, 1 por 1, entre amigos) -------------
create table public.intercambios (
  id          bigint generated always as identity primary key,
  de          uuid not null references public.jugadores(id) on delete cascade,
  para        uuid not null references public.jugadores(id) on delete cascade,
  ofrece      int  not null references public.cartas(id),   -- carta que da quien propone
  pide        int  not null references public.cartas(id),   -- carta que quiere a cambio
  estado      text not null default 'pendiente'
              check (estado in ('pendiente', 'aceptado', 'rechazado', 'cancelado')),
  creado_en   timestamptz not null default now(),
  resuelto_en timestamptz,
  check (de <> para and ofrece <> pide)
);
create index intercambios_de   on public.intercambios (de);
create index intercambios_para on public.intercambios (para);

-- Todo pasa por funciones: las tablas no se leen ni se editan desde la pagina
alter table public.amistades    enable row level security;
alter table public.intercambios enable row level security;

-- 4. FUNCIONES DE AMIGOS ------------------------------------------------------
create or replace function public.son_amigos(a uuid, b uuid)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.amistades
    where estado = 'aceptada' and ((de = a and para = b) or (de = b and para = a)));
$$;

create or replace function public.enviar_solicitud(p_codigo text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid  uuid := auth.uid();
  otro public.jugadores%rowtype;
  a    public.amistades%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into otro from public.jugadores where codigo = upper(trim(p_codigo));
  if not found then
    raise exception 'No existe ningun jugador con ese ID';
  end if;
  if otro.id = uid then
    raise exception 'Ese es tu propio ID';
  end if;

  select * into a from public.amistades
   where (de = uid and para = otro.id) or (de = otro.id and para = uid);

  if found then
    if a.estado = 'aceptada' then
      raise exception 'Ya son amigos';
    elsif a.de = uid then
      raise exception 'Ya le enviaste una solicitud';
    else
      -- esa persona ya te habia enviado una: se aceptan al instante
      update public.amistades set estado = 'aceptada' where id = a.id;
      return jsonb_build_object('estado', 'aceptada', 'nombre', otro.nombre);
    end if;
  end if;

  if (select count(*) from public.amistades where de = uid and estado = 'pendiente') >= 20 then
    raise exception 'Tienes demasiadas solicitudes pendientes';
  end if;

  insert into public.amistades (de, para) values (uid, otro.id);
  return jsonb_build_object('estado', 'pendiente', 'nombre', otro.nombre);
end;
$$;

create or replace function public.responder_solicitud(p_id bigint, p_aceptar boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_aceptar then
    update public.amistades set estado = 'aceptada'
     where id = p_id and para = uid and estado = 'pendiente';
  else
    delete from public.amistades where id = p_id and para = uid and estado = 'pendiente';
  end if;
  if not found then
    raise exception 'Solicitud no encontrada';
  end if;
end;
$$;

-- Sirve para cancelar una solicitud enviada o quitar a un amigo
create or replace function public.quitar_amistad(p_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  a   public.amistades%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into a from public.amistades where id = p_id and (de = uid or para = uid);
  if not found then
    raise exception 'Amistad no encontrada';
  end if;
  delete from public.amistades where id = a.id;
  -- los intercambios pendientes entre ambos ya no tienen sentido
  update public.intercambios set estado = 'cancelado', resuelto_en = now()
   where estado = 'pendiente'
     and ((de = a.de and para = a.para) or (de = a.para and para = a.de));
end;
$$;

create or replace function public.ver_amigos()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  return jsonb_build_object(
    'amigos', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'jugador', j.id, 'nombre', j.nombre, 'codigo', j.codigo)
                       order by lower(j.nombre))
      from public.amistades a
      join public.jugadores j on j.id = case when a.de = uid then a.para else a.de end
      where a.estado = 'aceptada' and (a.de = uid or a.para = uid)), '[]'::jsonb),
    'recibidas', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'nombre', j.nombre, 'codigo', j.codigo)
                       order by a.creado_en)
      from public.amistades a join public.jugadores j on j.id = a.de
      where a.estado = 'pendiente' and a.para = uid), '[]'::jsonb),
    'enviadas', coalesce((
      select jsonb_agg(jsonb_build_object('id', a.id, 'nombre', j.nombre, 'codigo', j.codigo)
                       order by a.creado_en)
      from public.amistades a join public.jugadores j on j.id = a.para
      where a.estado = 'pendiente' and a.de = uid), '[]'::jsonb)
  );
end;
$$;

-- Repetidas de un amigo (lo unico de su inventario que puedes ver)
create or replace function public.ver_repetidas(p_jugador uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if not public.son_amigos(uid, p_jugador) then
    raise exception 'Solo puedes ver las repetidas de tus amigos';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('carta_id', i.carta_id, 'repetidas', i.cantidad - 1) order by i.carta_id)
    from public.inventario i
    join public.cartas c on c.id = i.carta_id and c.activa
    where i.jugador_id = p_jugador and i.cantidad > 1), '[]'::jsonb);
end;
$$;

-- 5. FUNCIONES DE INTERCAMBIO -------------------------------------------------
create or replace function public.proponer_intercambio(p_para uuid, p_ofrece int, p_pide int)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if p_ofrece = p_pide then
    raise exception 'Elige dos cartas distintas';
  end if;
  if not public.son_amigos(uid, p_para) then
    raise exception 'Solo puedes intercambiar con tus amigos';
  end if;
  if not exists (select 1 from public.inventario
                  where jugador_id = uid and carta_id = p_ofrece and cantidad > 1) then
    raise exception 'Solo puedes ofrecer cartas que tengas repetidas';
  end if;
  if not exists (select 1 from public.inventario
                  where jugador_id = p_para and carta_id = p_pide and cantidad > 1) then
    raise exception 'Tu amigo no tiene esa carta repetida';
  end if;
  if exists (select 1 from public.intercambios
              where de = uid and para = p_para and ofrece = p_ofrece and pide = p_pide
                and estado = 'pendiente') then
    raise exception 'Ya enviaste esa propuesta';
  end if;
  if (select count(*) from public.intercambios where de = uid and estado = 'pendiente') >= 10 then
    raise exception 'Tienes demasiadas propuestas pendientes';
  end if;

  insert into public.intercambios (de, para, ofrece, pide) values (uid, p_para, p_ofrece, p_pide);
end;
$$;

create or replace function public.cancelar_intercambio(p_id bigint)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  update public.intercambios set estado = 'cancelado', resuelto_en = now()
   where id = p_id and de = uid and estado = 'pendiente';
  if not found then
    raise exception 'Intercambio no encontrado';
  end if;
end;
$$;

-- Acepta o rechaza una propuesta que te enviaron. Al aceptar, cada uno da 1 repetida y recibe 1.
create or replace function public.responder_intercambio(p_id bigint, p_aceptar boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid      uuid := auth.uid();
  t        public.intercambios%rowtype;
  c        public.cartas%rowtype;
  es_nueva boolean;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into t from public.intercambios where id = p_id for update;
  if not found or t.para <> uid then
    raise exception 'Intercambio no encontrado';
  end if;
  if t.estado <> 'pendiente' then
    raise exception 'Este intercambio ya no esta disponible';
  end if;

  if not p_aceptar then
    update public.intercambios set estado = 'rechazado', resuelto_en = now() where id = t.id;
    return jsonb_build_object('estado', 'rechazado');
  end if;

  -- bloquea a los dos jugadores siempre en el mismo orden (evita bloqueos cruzados)
  perform 1 from public.jugadores where id in (t.de, t.para) order by id for update;

  if not public.son_amigos(t.de, t.para) then
    raise exception 'Ya no son amigos';
  end if;
  if not exists (select 1 from public.inventario
                  where jugador_id = t.de and carta_id = t.ofrece and cantidad > 1) then
    raise exception 'Quien propuso ya no tiene esa carta repetida';
  end if;
  if not exists (select 1 from public.inventario
                  where jugador_id = t.para and carta_id = t.pide and cantidad > 1) then
    raise exception 'Ya no tienes esa carta repetida';
  end if;

  update public.inventario set cantidad = cantidad - 1 where jugador_id = t.de   and carta_id = t.ofrece;
  update public.inventario set cantidad = cantidad - 1 where jugador_id = t.para and carta_id = t.pide;

  insert into public.inventario (jugador_id, carta_id, cantidad) values (t.de, t.pide, 1)
  on conflict (jugador_id, carta_id) do update set cantidad = public.inventario.cantidad + 1;

  insert into public.inventario (jugador_id, carta_id, cantidad) values (t.para, t.ofrece, 1)
  on conflict (jugador_id, carta_id) do update set cantidad = public.inventario.cantidad + 1
  returning (cantidad = 1) into es_nueva;

  update public.intercambios set estado = 'aceptado', resuelto_en = now() where id = t.id;

  select * into c from public.cartas where id = t.ofrece;
  return jsonb_build_object(
    'estado', 'aceptado',
    'carta', jsonb_build_object('id', c.id, 'nombre', c.nombre, 'rareza', c.rareza,
                                'archivo', c.archivo, 'nueva', es_nueva));
end;
$$;

create or replace function public.ver_intercambios()
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  return jsonb_build_object(
    'recibidos', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'nombre', j.nombre, 'ofrece', t.ofrece, 'pide', t.pide)
                       order by t.creado_en)
      from public.intercambios t join public.jugadores j on j.id = t.de
      where t.para = uid and t.estado = 'pendiente'), '[]'::jsonb),
    'enviados', coalesce((
      select jsonb_agg(jsonb_build_object('id', t.id, 'nombre', j.nombre, 'ofrece', t.ofrece, 'pide', t.pide)
                       order by t.creado_en)
      from public.intercambios t join public.jugadores j on j.id = t.para
      where t.de = uid and t.estado = 'pendiente'), '[]'::jsonb),
    'historial', coalesce((
      select jsonb_agg(x.fila order by x.cuando desc)
      from (
        select t.resuelto_en as cuando,
               jsonb_build_object('id', t.id, 'estado', t.estado,
                 'nombre', j.nombre,
                 'di', case when t.de = uid then t.ofrece else t.pide end,
                 'recibi', case when t.de = uid then t.pide else t.ofrece end) as fila
        from public.intercambios t
        join public.jugadores j on j.id = case when t.de = uid then t.para else t.de end
        where (t.de = uid or t.para = uid) and t.estado in ('aceptado', 'rechazado')
        order by t.resuelto_en desc
        limit 10
      ) x), '[]'::jsonb)
  );
end;
$$;

-- 6. PERMISOS -------------------------------------------------------------------
revoke execute on function public.son_amigos(uuid, uuid)                    from public, anon, authenticated;
revoke execute on function public.cambiar_gemas_a(text, int)                from public, anon;
revoke execute on function public.enviar_solicitud(text)                    from public, anon;
revoke execute on function public.responder_solicitud(bigint, boolean)      from public, anon;
revoke execute on function public.quitar_amistad(bigint)                    from public, anon;
revoke execute on function public.ver_amigos()                              from public, anon;
revoke execute on function public.ver_repetidas(uuid)                       from public, anon;
revoke execute on function public.proponer_intercambio(uuid, int, int)      from public, anon;
revoke execute on function public.cancelar_intercambio(bigint)              from public, anon;
revoke execute on function public.responder_intercambio(bigint, boolean)   from public, anon;
revoke execute on function public.ver_intercambios()                        from public, anon;

grant execute on function public.cambiar_gemas_a(text, int)                 to authenticated;
grant execute on function public.enviar_solicitud(text)                     to authenticated;
grant execute on function public.responder_solicitud(bigint, boolean)       to authenticated;
grant execute on function public.quitar_amistad(bigint)                     to authenticated;
grant execute on function public.ver_amigos()                               to authenticated;
grant execute on function public.ver_repetidas(uuid)                        to authenticated;
grant execute on function public.proponer_intercambio(uuid, int, int)       to authenticated;
grant execute on function public.cancelar_intercambio(bigint)               to authenticated;
grant execute on function public.responder_intercambio(bigint, boolean)    to authenticated;
grant execute on function public.ver_intercambios()                         to authenticated;

notify pgrst, 'reload schema';
