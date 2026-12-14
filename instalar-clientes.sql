-- Fichas de clientes (migración sobre instalar-roles.sql; no borra datos)
create table if not exists ph.fichas (ck text primary key, etiqueta text not null default '', nota text not null default '', editado_por text not null default '', editado timestamptz);
alter table ph.fichas enable row level security;
revoke all on ph.fichas from anon, authenticated, public;
-- identificador opaco del cliente: últimos 10 dígitos del WhatsApp (o el nombre si no hay)
create table if not exists ph.fichas_rp (rp text primary key, telefono text not null default '', nota text not null default '', editado_por text not null default '', editado timestamptz);
alter table ph.fichas_rp enable row level security;
revoke all on ph.fichas_rp from anon, authenticated, public;
create table if not exists ph.reservas (
  id bigserial primary key, ticket text not null unique default upper(substr(md5(random()::text||clock_timestamp()::text),1,8)),
  noche date not null, mesa int, titular text not null, telefono text not null default '', ck text not null default '',
  personas int not null default 1, rp text not null default '', hora text not null default '', consumo text not null default '', nota text not null default '',
  estado text not null default 'reservada' check (estado in ('reservada','llego','no_llego','cancelada')),
  creado_por text not null default '', creado timestamptz not null default now(), estado_por text not null default '', estado_hora timestamptz
);
alter table ph.reservas enable row level security;
revoke all on ph.reservas from anon, authenticated, public;
create table if not exists ph.contenido (
  id bigserial primary key, titulo text not null, tipo text not null default 'flyer' check (tipo in ('flyer','video','historia','foto')),
  url text not null, poster text not null default '', texto text not null default '', desde date, hasta date,
  activo boolean not null default true, creado_por text not null default '', creado timestamptz not null default now()
);
alter table ph.contenido enable row level security;
revoke all on ph.contenido from anon, authenticated, public;
create or replace function ph.ck(w text, n text) returns text language sql immutable set search_path = '' as $$
  select ph.h('ck:'||coalesce(nullif(right(regexp_replace(coalesce(w,''),'\D','','g'),10),''),'n:'||lower(coalesce(n,''))))
$$;
create or replace function public.ph_api(p_action text, p_token text, p_code text default null, p_noche text default null,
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
    when 'hostess' then array['ping','validate','lista','mi_pin','reservas','reserva_estado']
    when 'rp'      then array['ping','mis','mi_pin','contenido']
    when 'gerente' then array['ping','validate','lista','report','corregir','participantes','ganador','mi_pin','clientes','cliente','cliente_nota','rps','rp_ficha','rp_nota','noche_rp','contenido','contenido_add','contenido_estado','reservas','reserva_crear','reserva_estado']
    else array['ping','validate','lista','report','corregir','participantes','ganador','mi_pin','clientes','cliente','cliente_nota','rps','rp_ficha','rp_nota','noche_rp','contenido','contenido_add','contenido_estado','reservas','reserva_crear','reserva_estado','usuarios','usuario_crear','usuario_estado','usuario_pin','bitacora'] end;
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
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('nombre',nombre,'estado',estado,'tipo',tipo,'ck',case when u.rol in ('admin','gerente') then ph.ck(wa,nombre) end) order by nombre)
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

  elsif p_action = 'clientes' then   -- todos los clientes (una ficha por WhatsApp)
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(x order by (x->>'ultima') desc, x->>'nombre') from (
      select jsonb_build_object('ck',ph.ck(max(rg.wa),max(rg.nombre)),'nombre',(array_agg(rg.nombre order by rg.noche desc))[1],'wa',max(rg.wa),
             'visitas',count(*),'entradas',count(*) filter (where rg.estado='entró'),'ultima',max(rg.noche)::text,
             'nacimiento',coalesce(max(rg.nacimiento),''),'promos',coalesce(bool_or(rg.acepta_promos),false),
             'instagram',coalesce(max(rg.instagram),''),'rp',coalesce((array_agg(rg.rp order by rg.noche desc))[1],''),
             'etiqueta',coalesce(max(f.etiqueta),'')) x
        from ph.registros rg left join ph.fichas f on f.ck = ph.ck(rg.wa,rg.nombre)
       where coalesce(nullif(p_nota,''),'') = '' or lower(rg.nombre) like '%'||lower(p_nota)||'%' or rg.wa like '%'||p_nota||'%'
       group by ph.ck(rg.wa,rg.nombre) order by max(rg.noche) desc limit 2000) t),'[]'::jsonb));

  elsif p_action = 'cliente' then    -- ficha de un cliente
    if not exists(select 1 from ph.registros where ph.ck(wa,nombre) = p_code) then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    return jsonb_build_object('ok',true,
      'nombre',(select nombre from ph.registros where ph.ck(wa,nombre)=p_code order by noche desc limit 1),
      'wa',(select max(wa) from ph.registros where ph.ck(wa,nombre)=p_code),
      'instagram',(select max(instagram) from ph.registros where ph.ck(wa,nombre)=p_code),
      'nacimiento',(select max(nacimiento) from ph.registros where ph.ck(wa,nombre)=p_code),
      'promos',(select bool_or(acepta_promos) from ph.registros where ph.ck(wa,nombre)=p_code),
      'etiqueta',coalesce((select etiqueta from ph.fichas where ck=p_code),''),
      'nota',coalesce((select nota from ph.fichas where ck=p_code),''),
      'reservas',coalesce((select jsonb_agg(jsonb_build_object('noche',noche::text,'mesa',mesa,'personas',personas,'estado',estado,'consumo',consumo,'ticket',ticket) order by noche desc) from ph.reservas where ck=p_code),'[]'::jsonb),
      'historial',coalesce((select jsonb_agg(jsonb_build_object('noche',noche::text,'estado',estado,'rp',rp,'tipo',tipo,'hora',ph.hora(hora_entrada)) order by noche desc)
         from ph.registros where ph.ck(wa,nombre)=p_code),'[]'::jsonb));

  elsif p_action = 'cliente_nota' then
    if not exists(select 1 from ph.registros where ph.ck(wa,nombre) = p_code) then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    insert into ph.fichas(ck,etiqueta,nota,editado_por,editado) values (p_code,left(coalesce(d->>'etiqueta',''),30),left(coalesce(d->>'nota',''),300),u.usuario,now())
      on conflict (ck) do update set etiqueta=excluded.etiqueta, nota=excluded.nota, editado_por=excluded.editado_por, editado=excluded.editado;
    perform ph.log(u.usuario,'cliente_nota',left(p_code,6));
    return jsonb_build_object('ok',true);

  elsif p_action = 'rps' then        -- todos los RPs (con o sin usuario)
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(x order by (x->>'reg')::int desc) from (
      select jsonb_build_object('rp',lower(rg.rp),'reg',count(*),'ent',count(*) filter (where rg.estado='entró'),'ultima',max(rg.noche)::text,
             'usuario',bool_or(us.usuario is not null)) x
        from ph.registros rg left join ph.usuarios us on us.usuario=lower(rg.rp) and us.rol='rp' where rg.rp <> '' group by lower(rg.rp)) t),'[]'::jsonb));

  elsif p_action = 'rp_ficha' then
    return jsonb_build_object('ok',true,'rp',lower(p_code),
      'usuario',(select jsonb_build_object('nombre',nombre,'activo',activo) from ph.usuarios where usuario=lower(p_code) and rol='rp'),
      'telefono',coalesce((select telefono from ph.fichas_rp where rp=lower(p_code)),''),
      'nota',coalesce((select nota from ph.fichas_rp where rp=lower(p_code)),''),
      'reg',(select count(*) from ph.registros where lower(rp)=lower(p_code)),
      'ent',(select count(*) from ph.registros where lower(rp)=lower(p_code) and estado='entró'),
      'noches',coalesce((select jsonb_agg(jsonb_build_object('noche',nn::text,'reg',a,'ent',b) order by nn desc) from
         (select noche nn, count(*) a, count(*) filter (where estado='entró') b from ph.registros where lower(rp)=lower(p_code) group by 1 order by 1 desc limit 20) t),'[]'::jsonb),
      'clientes',coalesce((select jsonb_agg(jsonb_build_object('ck',ph.ck(wa,nombre),'nombre',nombre,'estado',estado,'noche',noche::text) order by noche desc, nombre)
         from (select * from ph.registros where lower(rp)=lower(p_code) order by noche desc, nombre limit 100) q),'[]'::jsonb));

  elsif p_action = 'rp_nota' then
    insert into ph.fichas_rp(rp,telefono,nota,editado_por,editado) values (lower(p_code),left(coalesce(d->>'telefono',''),20),left(coalesce(d->>'nota',''),300),u.usuario,now())
      on conflict (rp) do update set telefono=excluded.telefono, nota=excluded.nota, editado_por=excluded.editado_por, editado=excluded.editado;
    perform ph.log(u.usuario,'rp_nota',lower(p_code));
    return jsonb_build_object('ok',true);

  elsif p_action = 'reservas' then
    begin n := coalesce(nullif(p_noche,''),ph.hoy()::text)::date; exception when others then n := ph.hoy(); end;
    return jsonb_build_object('ok',true,'noche',n::text,'lista',coalesce((select jsonb_agg(jsonb_build_object('id',id,'ticket',ticket,'mesa',mesa,'titular',titular,'telefono',telefono,'personas',personas,
        'rp',rp,'hora',hora,'consumo',consumo,'nota',nota,'estado',estado,'ck',case when u.rol in ('admin','gerente') then ck end) order by mesa nulls last, titular)
      from ph.reservas where noche=n and estado<>'cancelada'),'[]'::jsonb));

  elsif p_action = 'reserva_crear' then
    if u.rol = 'hostess' then return jsonb_build_object('ok',false,'msg','Sin permiso'); end if;
    if coalesce(trim(d->>'titular'),'') = '' then return jsonb_build_object('ok',false,'msg','Falta el nombre del titular'); end if;
    if coalesce((d->>'personas')::int,0) not between 1 and 40 then return jsonb_build_object('ok',false,'msg','Personas: de 1 a 40'); end if;
    begin n := coalesce(nullif(d->>'noche',''),ph.hoy()::text)::date; exception when others then return jsonb_build_object('ok',false,'msg','Fecha no válida'); end;
    if nullif(d->>'mesa','') is not null and exists(select 1 from ph.reservas where noche=n and mesa=(d->>'mesa')::int and estado<>'cancelada') then
      return jsonb_build_object('ok',false,'msg','Esa mesa ya está reservada'); end if;
    insert into ph.reservas(noche,mesa,titular,telefono,ck,personas,rp,hora,consumo,nota,creado_por) values
      (n,nullif(d->>'mesa','')::int,left(trim(d->>'titular'),80),left(coalesce(d->>'telefono',''),20),ph.ck(d->>'telefono',d->>'titular'),(d->>'personas')::int,
       lower(left(coalesce(d->>'rp',''),30)),left(coalesce(d->>'hora',''),10),left(coalesce(d->>'consumo',''),120),left(coalesce(d->>'nota',''),300),u.usuario)
      returning ticket into c;
    perform ph.log(u.usuario,'reserva_crear',(d->>'titular')||' · mesa '||coalesce(d->>'mesa','-'));
    return jsonb_build_object('ok',true,'ticket',c);

  elsif p_action = 'reserva_estado' then
    if coalesce(d->>'estado','') not in ('reservada','llego','no_llego','cancelada') then return jsonb_build_object('ok',false,'msg','Estado no válido'); end if;
    if d->>'estado' = 'cancelada' and u.rol = 'hostess' then return jsonb_build_object('ok',false,'msg','Sin permiso'); end if;
    update ph.reservas set estado=d->>'estado', estado_por=u.usuario, estado_hora=now()
     where id=(d->>'id')::bigint and (noche=ph.hoy() or u.rol in ('admin','gerente'));
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    perform ph.log(u.usuario,'reserva_estado',(d->>'id')||' → '||(d->>'estado'));
    return jsonb_build_object('ok',true);

  elsif p_action = 'noche_rp' then   -- lista de una noche (de un RP, '-' = sin RP, vacío = todos)
    begin n := coalesce(nullif(p_noche,''),ph.hoy()::text)::date; exception when others then n := ph.hoy(); end;
    return jsonb_build_object('ok',true,'noche',n::text,'lista',coalesce((select jsonb_agg(jsonb_build_object('ck',ph.ck(rg.wa,rg.nombre),'nombre',rg.nombre,'estado',rg.estado,
        'hora',ph.hora(rg.hora_entrada),'tipo',rg.tipo,'rp',rg.rp,'etiqueta',coalesce(f.etiqueta,''),
        'mesa',(select min(rv.mesa) from ph.reservas rv where rv.ck=ph.ck(rg.wa,rg.nombre) and rv.noche=n and rv.estado<>'cancelada')) order by (rg.estado='entró'), rg.nombre)
      from ph.registros rg left join ph.fichas f on f.ck=ph.ck(rg.wa,rg.nombre)
      where rg.noche=n and (coalesce(p_code,'')='' or (p_code='-' and rg.rp='') or lower(rg.rp)=lower(p_code))),'[]'::jsonb));

  elsif p_action = 'contenido' then   -- material de la semana para compartir (RP, gerente, admin)
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('id',id,'titulo',titulo,'tipo',tipo,'url',url,'poster',poster,'texto',texto,
        'desde',desde::text,'hasta',hasta::text,'activo',activo) order by creado desc, id desc)
      from ph.contenido where (activo and (hasta is null or hasta >= ph.hoy())) or (u.rol in ('admin','gerente') and coalesce(p_code,'')='todo')),'[]'::jsonb));

  elsif p_action = 'contenido_add' then
    if coalesce(trim(d->>'titulo'),'') = '' or coalesce(trim(d->>'url'),'') = '' then return jsonb_build_object('ok',false,'msg','Falta el título o el enlace'); end if;
    if coalesce(d->>'tipo','flyer') not in ('flyer','video','historia','foto') then return jsonb_build_object('ok',false,'msg','Tipo no válido'); end if;
    insert into ph.contenido(titulo,tipo,url,poster,texto,desde,hasta,creado_por) values
      (left(trim(d->>'titulo'),80),coalesce(d->>'tipo','flyer'),left(trim(d->>'url'),500),left(coalesce(d->>'poster',''),500),left(coalesce(d->>'texto',''),600),
       nullif(d->>'desde','')::date,nullif(d->>'hasta','')::date,u.usuario);
    perform ph.log(u.usuario,'contenido_add',left(d->>'titulo',60));
    return jsonb_build_object('ok',true);

  elsif p_action = 'contenido_estado' then
    update ph.contenido set activo = coalesce((d->>'activo')::boolean,true) where id = (d->>'id')::bigint;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    perform ph.log(u.usuario,'contenido_estado',(d->>'id')||' → '||(d->>'activo'));
    return jsonb_build_object('ok',true);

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
revoke all on function public.ph_api(text,text,text,text,text,text,text,jsonb) from public;
grant execute on function public.ph_api(text,text,text,text,text,text,text,jsonb) to anon, authenticated;
