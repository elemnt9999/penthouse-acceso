-- ============================================================
-- Penthouse · Acceso rápido — VERSIÓN CON USUARIOS Y ROLES
-- Reemplaza la instalación anterior (borra el esquema "ph" y lo crea de nuevo).
-- Roles:  admin · gerente · rp · hostess      (el superusuario es el dueño de Supabase)
-- Cada persona entra con usuario + PIN de 6 dígitos. Todo se valida aquí, en la base.
-- ============================================================
drop schema if exists ph cascade;
drop function if exists public.ph_api(text,text,text,text,text,text,text);
drop function if exists public.ph_registrar(jsonb);
create schema ph;

create table ph.usuarios (
  id bigserial primary key,
  usuario text not null unique check (usuario ~ '^[a-z0-9_]{3,24}$'),
  nombre text not null,
  rol text not null check (rol in ('admin','gerente','rp','hostess')),
  salt text not null default replace(gen_random_uuid()::text,'-',''),
  pin_hash text not null,
  activo boolean not null default true,
  creado timestamptz not null default now()
);
create table ph.sesiones (token_hash text primary key, usuario_id bigint not null references ph.usuarios(id) on delete cascade, expira timestamptz not null);
create table ph.intentos (id bigserial primary key, usuario text not null, hora timestamptz not null default now());
create table ph.bitacora (id bigserial primary key, hora timestamptz not null default now(), quien text, accion text, detalle text);
create table ph.registros (
  codigo text primary key, noche date not null, nombre text not null,
  wa text not null default '', nacimiento text not null default '', instagram text not null default '',
  rp text not null default '', tipo text not null default 'web', acepta_promos boolean not null default false,
  estado text not null default 'registrado', hora_registro timestamptz not null default now(),
  hora_entrada timestamptz, marcado text not null default '', escaneo_por text not null default ''
);
create index registros_noche on ph.registros(noche);
create index registros_rp on ph.registros(lower(rp));
create table ph.rifa (
  id bigserial primary key, fecha_sorteo timestamptz not null default now(), codigo text, nombre text,
  wa text, rp text, noche_asistencia date, nota text, hecho_por text
);

alter table ph.usuarios enable row level security;  alter table ph.sesiones enable row level security;
alter table ph.intentos enable row level security;  alter table ph.bitacora enable row level security;
alter table ph.registros enable row level security; alter table ph.rifa enable row level security;
revoke all on schema ph from anon, authenticated, public;
revoke all on all tables in schema ph from anon, authenticated, public;
revoke all on all sequences in schema ph from anon, authenticated, public;

-- ---------- utilidades internas ----------
create function ph.hoy() returns date language sql stable as
$$ select ((now() at time zone 'America/Mexico_City') - interval '7 hours')::date $$;
create function ph.cod(v text) returns text language sql immutable as
$$ select upper(regexp_replace(left(coalesce(v,''),8),'[^A-Za-z0-9]','','g')) $$;
create function ph.hora(t timestamptz) returns text language sql stable as
$$ select case when t is null then '' else to_char(t at time zone 'America/Mexico_City','HH24:MI') end $$;
create function ph.h(t text) returns text language sql immutable as
$$ select encode(sha256(convert_to(coalesce(t,''),'utf8')),'hex') $$;
create function ph.total_hoy() returns int language sql stable as
$$ select count(*)::int from ph.registros where noche = ph.hoy() and estado = 'entró' $$;
create function ph.log(quien text, accion text, detalle text) returns void language sql as
$$ insert into ph.bitacora(quien,accion,detalle) values (quien,accion,left(detalle,300)) $$;

-- Crear usuario (la usa la app y también el superusuario desde el SQL Editor)
create function ph.nuevo_usuario(p_usuario text, p_nombre text, p_rol text, p_pin text) returns void language plpgsql as $$
declare s text := replace(gen_random_uuid()::text,'-','');
begin
  if p_pin !~ '^[0-9]{6}$' then raise exception 'El PIN debe tener 6 dígitos'; end if;
  insert into ph.usuarios(usuario,nombre,rol,salt,pin_hash) values (lower(p_usuario), left(trim(p_nombre),60), p_rol, s, ph.h(s||':'||lower(p_usuario)||':'||p_pin));
end $$;

-- ---------- registro público (celular del cliente) ----------
create function public.ph_registrar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c text := ph.cod(p->>'codigo'); n date; nom text := left(trim(coalesce(p->>'nombre','')),80);
begin
  if length(c) < 4 then return jsonb_build_object('ok',false,'msg','Código inválido'); end if;
  if nom = '' then return jsonb_build_object('ok',false,'msg','Falta el nombre'); end if;
  begin n := coalesce((p->>'noche')::date, ph.hoy()); exception when others then n := ph.hoy(); end;
  if n < ph.hoy() - 1 or n > ph.hoy() + 45 then n := ph.hoy(); end if;
  insert into ph.registros(codigo,noche,nombre,wa,nacimiento,instagram,rp,tipo,acepta_promos)
  values (c, n, nom, left(regexp_replace(coalesce(p->>'wa',''),'[^0-9]','','g'),10), left(coalesce(p->>'nac',''),10),
          left(coalesce(p->>'ig',''),40), lower(left(coalesce(p->>'rrpp',''),40)),
          left(coalesce(nullif(p->>'tipo',''),'web'),12), coalesce((p->>'acepta_promos')::boolean,false))
  on conflict (codigo) do nothing;
  if not found then return jsonb_build_object('ok',true,'dup',true); end if;
  return jsonb_build_object('ok',true);
end $$;

-- ---------- entrar con usuario + PIN ----------
create function public.ph_login(p_usuario text, p_pin text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare u ph.usuarios; t text; us text := lower(trim(coalesce(p_usuario,'')));
begin
  if (select count(*) from ph.intentos where usuario = us and hora > now() - interval '10 minutes') >= 6 then
    return jsonb_build_object('ok',false,'msg','Demasiados intentos. Espera 10 minutos.'); end if;
  select * into u from ph.usuarios where usuario = us and activo;
  if not found or u.pin_hash <> ph.h(u.salt||':'||us||':'||coalesce(p_pin,'')) then
    insert into ph.intentos(usuario) values (us);
    return jsonb_build_object('ok',false,'msg','Usuario o PIN incorrecto'); end if;
  delete from ph.sesiones where expira < now();
  t := replace(gen_random_uuid()::text || gen_random_uuid()::text,'-','');
  insert into ph.sesiones(token_hash,usuario_id,expira) values (ph.h(t), u.id, now() + interval '14 hours');
  perform ph.log(u.usuario,'login','');
  return jsonb_build_object('ok',true,'token',t,'rol',u.rol,'nombre',u.nombre,'usuario',u.usuario);
end $$;

-- ---------- todo lo demás (con sesión) ----------
create function public.ph_api(p_action text, p_token text, p_code text default null, p_noche text default null,
  p_desde text default null, p_hasta text default null, p_nota text default null, p_datos jsonb default null)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  u ph.usuarios; r ph.registros; n date; d jsonb := coalesce(p_datos,'{}'::jsonb); c text := ph.cod(p_code);
  ok_acc text[];
begin
  select us.* into u from ph.sesiones se join ph.usuarios us on us.id = se.usuario_id
   where se.token_hash = ph.h(p_token) and se.expira > now() and us.activo;
  if not found then return jsonb_build_object('ok',false,'msg','Sesión vencida'); end if;

  ok_acc := case u.rol
    when 'hostess' then array['ping','validate','lista','mi_pin']
    when 'rp'      then array['ping','mis','mi_pin']
    when 'gerente' then array['ping','validate','lista','report','corregir','participantes','ganador','mi_pin']
    else array['ping','validate','lista','report','corregir','participantes','ganador','mi_pin','usuarios','usuario_crear','usuario_estado','usuario_pin','bitacora'] end;
  if not (p_action = any(ok_acc)) then return jsonb_build_object('ok',false,'msg','Sin permiso'); end if;

  if p_action = 'validate' then
    select * into r from ph.registros where codigo = c for update;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    if r.noche <> ph.hoy() then return jsonb_build_object('ok',false,'msg','Pase de otra noche'); end if;
    if r.estado = 'entró' then
      return jsonb_build_object('ok',false,'msg','Ya usado','nombre',r.nombre,'hora',ph.hora(r.hora_entrada)); end if;
    update ph.registros set estado='entró', hora_entrada=now(), escaneo_por=u.usuario where codigo=c;
    return jsonb_build_object('ok',true,'nombre',r.nombre,'rp',r.rp,'tipo',r.tipo,'total',ph.total_hoy());

  elsif p_action = 'lista' then
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('nombre',nombre,'estado',estado,'tipo',tipo) order by nombre)
      from ph.registros where noche = ph.hoy()),'[]'::jsonb));

  elsif p_action = 'mis' then   -- el RP solo ve lo suyo: sin WhatsApp, sin otros RPs
    return jsonb_build_object('ok',true,'rp',u.usuario,
      'registrados',(select count(*) from ph.registros where lower(rp)=u.usuario),
      'entraron',(select count(*) from ph.registros where lower(rp)=u.usuario and estado='entró'),
      'noches',coalesce((select jsonb_agg(jsonb_build_object('noche',nn::text,'reg',a,'ent',b) order by nn desc) from
         (select noche nn, count(*) a, count(*) filter (where estado='entró') b from ph.registros where lower(rp)=u.usuario group by 1 order by 1 desc limit 12) t),'[]'::jsonb),
      'lista',coalesce((select jsonb_agg(jsonb_build_object('nombre',nombre,'estado',estado,'noche',noche::text) order by noche desc, nombre)
         from (select * from ph.registros where lower(rp)=u.usuario order by noche desc, nombre limit 300) q),'[]'::jsonb));

  elsif p_action = 'report' then
    begin n := coalesce(nullif(p_noche,''),ph.hoy()::text)::date; exception when others then n := ph.hoy(); end;
    return jsonb_build_object('ok',true,'noche',n::text,
      'total',(select count(*) from ph.registros where noche=n),
      'entraron',(select count(*) from ph.registros where noche=n and estado='entró'),
      'manual',(select count(*) from ph.registros where noche=n and estado='entró' and marcado like 'manual%'),
      'rps',coalesce((select jsonb_agg(jsonb_build_object('rp',k,'reg',a,'ent',b)) from
         (select coalesce(nullif(rp,''),'Sin RP') k, count(*) a, count(*) filter (where estado='entró') b
          from ph.registros where noche=n group by 1 order by 2 desc) t),'[]'::jsonb),
      'tipos',coalesce((select jsonb_agg(jsonb_build_object('tipo',k,'reg',a,'ent',b)) from
         (select coalesce(nullif(tipo,''),'web') k, count(*) a, count(*) filter (where estado='entró') b
          from ph.registros where noche=n group by 1) t),'[]'::jsonb),
      'pendientes',coalesce((select jsonb_agg(jsonb_build_object('codigo',codigo,'nombre',nombre,'rp',rp) order by nombre)
          from ph.registros where noche=n and estado<>'entró'),'[]'::jsonb),
      'golden','[]'::jsonb);

  elsif p_action = 'corregir' then
    select * into r from ph.registros where codigo = c for update;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    if r.estado <> 'entró' then
      update ph.registros set estado='entró', hora_entrada=now(), marcado='manual:'||u.usuario where codigo=c;
      perform ph.log(u.usuario,'corregir',r.nombre||' ('||c||')'); end if;
    return jsonb_build_object('ok',true,'nombre',r.nombre);

  elsif p_action = 'participantes' then
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('codigo',codigo,'nombre',nombre,'wa',wa,'rp',rp,'noche',noche::text))
      from ph.registros where estado='entró'
        and noche >= coalesce(nullif(p_desde,'')::date,'0001-01-01') and noche <= coalesce(nullif(p_hasta,'')::date,'9999-12-31')),'[]'::jsonb));

  elsif p_action = 'ganador' then   -- solo anota quién ganó; el acceso lo maneja el club fuera del sistema
    select * into r from ph.registros where codigo = c;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    insert into ph.rifa(codigo,nombre,wa,rp,noche_asistencia,nota,hecho_por) values (r.codigo,r.nombre,r.wa,r.rp,r.noche,left(coalesce(p_nota,''),120),u.usuario);
    perform ph.log(u.usuario,'sorteo',r.nombre||' ('||c||')');
    return jsonb_build_object('ok',true,'ganador',jsonb_build_object('nombre',r.nombre));

  elsif p_action = 'mi_pin' then
    if coalesce(d->>'pin','') !~ '^[0-9]{6}$' then return jsonb_build_object('ok',false,'msg','El PIN debe tener 6 dígitos'); end if;
    update ph.usuarios set pin_hash = ph.h(salt||':'||usuario||':'||(d->>'pin')) where id = u.id;
    perform ph.log(u.usuario,'cambio_pin','');
    return jsonb_build_object('ok',true);

  elsif p_action = 'usuarios' then
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('usuario',usuario,'nombre',nombre,'rol',rol,'activo',activo) order by rol, nombre) from ph.usuarios),'[]'::jsonb));

  elsif p_action = 'usuario_crear' then
    if d->>'rol' not in ('gerente','rp','hostess') then return jsonb_build_object('ok',false,'msg','Rol no permitido'); end if;
    if coalesce(d->>'usuario','') !~ '^[a-z0-9_]{3,24}$' then return jsonb_build_object('ok',false,'msg','Usuario: 3 a 24 letras minúsculas, números o _'); end if;
    if exists(select 1 from ph.usuarios where usuario = lower(d->>'usuario')) then return jsonb_build_object('ok',false,'msg','Ese usuario ya existe'); end if;
    if coalesce(d->>'pin','') !~ '^[0-9]{6}$' then return jsonb_build_object('ok',false,'msg','El PIN debe tener 6 dígitos'); end if;
    if coalesce(trim(d->>'nombre'),'') = '' then return jsonb_build_object('ok',false,'msg','Falta el nombre'); end if;
    perform ph.nuevo_usuario(d->>'usuario', d->>'nombre', d->>'rol', d->>'pin');
    perform ph.log(u.usuario,'usuario_crear',(d->>'usuario')||' · '||(d->>'rol'));
    return jsonb_build_object('ok',true);

  elsif p_action = 'usuario_estado' then
    update ph.usuarios set activo = coalesce((d->>'activo')::boolean,true) where usuario = lower(d->>'usuario') and rol <> 'admin';
    if not found then return jsonb_build_object('ok',false,'msg','No se pudo (los admin solo los cambia el superusuario)'); end if;
    if not coalesce((d->>'activo')::boolean,true) then delete from ph.sesiones where usuario_id = (select id from ph.usuarios where usuario = lower(d->>'usuario')); end if;
    perform ph.log(u.usuario,'usuario_estado',(d->>'usuario')||' → '||(d->>'activo'));
    return jsonb_build_object('ok',true);

  elsif p_action = 'usuario_pin' then
    if coalesce(d->>'pin','') !~ '^[0-9]{6}$' then return jsonb_build_object('ok',false,'msg','El PIN debe tener 6 dígitos'); end if;
    update ph.usuarios set pin_hash = ph.h(salt||':'||usuario||':'||(d->>'pin')) where usuario = lower(d->>'usuario') and rol <> 'admin';
    if not found then return jsonb_build_object('ok',false,'msg','No se pudo'); end if;
    perform ph.log(u.usuario,'usuario_pin',d->>'usuario');
    return jsonb_build_object('ok',true);

  elsif p_action = 'bitacora' then
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('hora',to_char(hora at time zone 'America/Mexico_City','DD/MM HH24:MI'),'quien',quien,'accion',accion,'detalle',detalle) order by id desc)
      from (select * from ph.bitacora order by id desc limit 80) b),'[]'::jsonb));
  end if;
  return jsonb_build_object('ok',true,'ping',true,'rol',u.rol,'nombre',u.nombre,'usuario',u.usuario);
end $$;

revoke all on function public.ph_registrar(jsonb) from public;
revoke all on function public.ph_login(text,text) from public;
revoke all on function public.ph_api(text,text,text,text,text,text,text,jsonb) from public;
grant execute on function public.ph_registrar(jsonb) to anon, authenticated;
grant execute on function public.ph_login(text,text) to anon, authenticated;
grant execute on function public.ph_api(text,text,text,text,text,text,text,jsonb) to anon, authenticated;
