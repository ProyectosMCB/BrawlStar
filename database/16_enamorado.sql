-- ALBUM BRAWL - Script 16: "Enamorado" (una sola vinculacion permanente + apodo + chat)
-- Pegar completo en Supabase > SQL Editor > Run (una sola vez, despues del script 15).
--
-- Que cambia:
--   * Cada cuenta puede vincularse con UNA sola persona, y la vinculacion YA NO SE PUEDE QUITAR.
--   * Una cuenta que ya tiene pareja no puede recibir ni enviar mas solicitudes. Solo pueden ser ustedes 2.
--   * Solo puede haber 1 solicitud enviada a la vez (se puede cancelar mientras nadie la acepte).
--   * Apodo: cada uno elige como llama al otro (solo lo ve quien lo pone).
--   * Chat privado entre los dos (maximo 500 caracteres por mensaje; se guardan los ultimos 500 mensajes).
--   * La mision "Agrega a 1 amigo" se desactiva y los logros de amigos se adaptan.
--
-- IMPORTANTE ANTES DE EJECUTAR: si ya tienes cuentas de prueba vinculadas entre si, esa vinculacion quedara
-- PERMANENTE. Para empezar limpio (solo ustedes dos), borra antes las vinculaciones de prueba con:
--     delete from public.amistades;
-- (borra tambien los intercambios pendientes entre cuentas; no toca cartas ni monedas).

begin;

alter table public.amistades add column if not exists apodo_de   text check (char_length(apodo_de)   <= 20);
alter table public.amistades add column if not exists apodo_para text check (char_length(apodo_para) <= 20);

create table if not exists public.mensajes (
  id          bigint generated always as identity primary key,
  amistad_id  bigint not null references public.amistades(id) on delete cascade,
  de          uuid   not null references public.jugadores(id) on delete cascade,
  texto       text   not null check (char_length(texto) between 1 and 500),
  creado_en   timestamptz not null default now(),
  leido_en    timestamptz
);
create index if not exists mensajes_chat on public.mensajes (amistad_id, id);
alter table public.mensajes enable row level security;     -- sin politicas: solo las funciones de abajo

-- 1. SOLO UNA PAREJA --------------------------------------------------------------------------
create or replace function public.tiene_pareja(p_uid uuid)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (select 1 from public.amistades
                  where estado = 'aceptada' and (de = p_uid or para = p_uid));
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

  -- bloquea a los dos (en orden fijo, para que no se crucen) y revisa que ninguno tenga pareja
  perform 1 from public.jugadores where id in (uid, otro.id) order by id for update;
  if public.tiene_pareja(uid) then
    raise exception 'Ya estas vinculado con tu pareja';
  end if;
  if public.tiene_pareja(otro.id) then
    raise exception 'Esa persona ya esta vinculada con alguien';
  end if;

  select * into a from public.amistades
   where (de = uid and para = otro.id) or (de = otro.id and para = uid);
  if found then
    if a.de = uid then
      raise exception 'Ya le enviaste una solicitud';
    end if;
    -- ella ya te habia enviado una: quedan vinculados
    update public.amistades set estado = 'aceptada' where id = a.id;
    delete from public.amistades where estado = 'pendiente' and (de in (uid, otro.id) or para in (uid, otro.id));
    perform public.registrar_evento(uid, 'amigo_agregado', 1);
    perform public.registrar_evento(otro.id, 'amigo_agregado', 1);
    return jsonb_build_object('estado', 'aceptada', 'nombre', otro.nombre);
  end if;

  if exists (select 1 from public.amistades where de = uid and estado = 'pendiente') then
    raise exception 'Ya tienes una solicitud enviada. Cancélala si quieres enviarla a otra persona';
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
  a   public.amistades%rowtype;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;

  select * into a from public.amistades where id = p_id and para = uid and estado = 'pendiente';
  if not found then
    raise exception 'Solicitud no encontrada';
  end if;

  if p_aceptar then
    perform 1 from public.jugadores where id in (a.de, a.para) order by id for update;
    if public.tiene_pareja(a.de) or public.tiene_pareja(a.para) then
      raise exception 'Una de las dos cuentas ya esta vinculada';
    end if;
    update public.amistades set estado = 'aceptada' where id = a.id;
    -- cualquier otra solicitud pendiente de los dos se descarta
    delete from public.amistades where estado = 'pendiente' and (de in (a.de, a.para) or para in (a.de, a.para));
    perform public.registrar_evento(a.de, 'amigo_agregado', 1);
    perform public.registrar_evento(a.para, 'amigo_agregado', 1);
  else
    delete from public.amistades where id = a.id;
  end if;
end;
$$;

-- Solo se puede cancelar/rechazar una solicitud PENDIENTE. La vinculacion aceptada es para siempre.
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
    raise exception 'Solicitud no encontrada';
  end if;
  if a.estado = 'aceptada' then
    raise exception 'La vinculacion es para siempre 💕';
  end if;
  delete from public.amistades where id = a.id;
end;
$$;

-- 2. PANTALLA "ENAMORADO" -----------------------------------------------------------------------
-- Mismo formato que antes (amigos / recibidas / enviadas) + apodo y mensajes sin leer.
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
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'jugador', j.id, 'nombre', j.nombre, 'codigo', j.codigo,
               'apodo',     case when a.de = uid then a.apodo_de   else a.apodo_para end,
               'me_dice',   case when a.de = uid then a.apodo_para else a.apodo_de   end,
               'sin_leer',  (select count(*) from public.mensajes m
                              where m.amistad_id = a.id and m.de <> uid and m.leido_en is null)))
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

-- Apodo con el que TU llamas a tu pareja (vacio = quitar apodo)
create or replace function public.poner_apodo(p_apodo text)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  ap  text := nullif(btrim(coalesce(p_apodo, '')), '');
  n   int;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if ap is not null and char_length(ap) > 20 then
    raise exception 'El apodo puede tener maximo 20 letras';
  end if;
  update public.amistades
     set apodo_de   = case when de   = uid then ap else apodo_de   end,
         apodo_para = case when para = uid then ap else apodo_para end
   where estado = 'aceptada' and (de = uid or para = uid);
  get diagnostics n = row_count;
  if n = 0 then
    raise exception 'Primero vincula tu cuenta con tu pareja';
  end if;
  return ap;
end;
$$;

-- 3. CHAT -------------------------------------------------------------------------------------------
create or replace function public.enviar_mensaje(p_texto text)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid uuid := auth.uid();
  a   public.amistades%rowtype;
  t   text := btrim(coalesce(p_texto, ''));
  mid bigint;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  if t = '' then
    raise exception 'Escribe un mensaje';
  end if;
  if char_length(t) > 500 then
    raise exception 'El mensaje es muy largo (maximo 500 letras)';
  end if;
  select * into a from public.amistades
   where estado = 'aceptada' and (de = uid or para = uid);
  if not found then
    raise exception 'Primero vincula tu cuenta con tu pareja';
  end if;

  insert into public.mensajes (amistad_id, de, texto) values (a.id, uid, t) returning id into mid;

  -- se guardan solo los ultimos 500 mensajes
  delete from public.mensajes
   where amistad_id = a.id
     and id < (select id from public.mensajes where amistad_id = a.id order by id desc offset 499 limit 1);
  return mid;
end;
$$;

-- Devuelve los mensajes con id mayor a p_desde (0 = los ultimos 100) y marca como leidos los que recibiste
create or replace function public.ver_chat(p_desde bigint default 0)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  uid  uuid := auth.uid();
  a    public.amistades%rowtype;
  msgs jsonb;
  vistos bigint;
begin
  if uid is null then
    raise exception 'Debes iniciar sesion';
  end if;
  select * into a from public.amistades
   where estado = 'aceptada' and (de = uid or para = uid);
  if not found then
    return jsonb_build_object('mensajes', '[]'::jsonb, 'leido_hasta', 0);
  end if;

  update public.mensajes set leido_en = now()
   where amistad_id = a.id and de <> uid and leido_en is null;

  select coalesce(jsonb_agg(jsonb_build_object(
           'id', x.id, 'mio', x.de = uid, 'texto', x.texto, 'creado_en', x.creado_en) order by x.id), '[]'::jsonb)
    into msgs
    from (select * from public.mensajes
           where amistad_id = a.id
             and (case when p_desde > 0 then id > p_desde else true end)
           order by id desc
           limit case when p_desde > 0 then 200 else 100 end) x;

  select coalesce(max(id), 0) into vistos from public.mensajes
   where amistad_id = a.id and de = uid and leido_en is not null;

  return jsonb_build_object('mensajes', msgs, 'leido_hasta', vistos);
end;
$$;

-- 4. MISIONES Y LOGROS ADAPTADOS ---------------------------------------------------------------------
update public.misiones_def set activa = false where clave = 'd_amigo1';
delete from public.logros_def where clave = 'amigos_5';
update public.logros_def
   set titulo = 'Enamorados', descripcion = 'Vincula tu cuenta con tu pareja', emoji = '💕'
 where clave = 'amigos_1';

-- 5. PERMISOS ------------------------------------------------------------------------------------------
revoke execute on function public.tiene_pareja(uuid)          from public, anon, authenticated;
revoke execute on function public.poner_apodo(text)           from public, anon;
revoke execute on function public.enviar_mensaje(text)        from public, anon;
revoke execute on function public.ver_chat(bigint)            from public, anon;
grant  execute on function public.poner_apodo(text)           to authenticated;
grant  execute on function public.enviar_mensaje(text)        to authenticated;
grant  execute on function public.ver_chat(bigint)            to authenticated;

commit;

notify pgrst, 'reload schema';
