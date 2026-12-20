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
  estado text not null default 'reservada' check (estado in ('solicitud','reservada','llego','no_llego','cancelada')),
  creado_por text not null default '', creado timestamptz not null default now(), estado_por text not null default '', estado_hora timestamptz
);
alter table ph.reservas drop constraint if exists reservas_estado_check;
alter table ph.reservas add constraint reservas_estado_check check (estado in ('solicitud','reservada','llego','no_llego','cancelada'));
update ph.reservas set estado='reservada' where estado='solicitud';   -- ya no hay solicitudes: todo entra directo
-- Aviso corto de lo último que pasó con la reserva (lo ve el RP): qué y quién
alter table ph.reservas add column if not exists aviso text not null default '';
alter table ph.reservas add column if not exists aviso_por text not null default '';
alter table ph.reservas add column if not exists aviso_hora timestamptz;
create or replace function ph.lbl_est(e text) returns text language sql immutable as $$
  select case e when 'solicitud' then 'Solicitud' when 'reservada' then 'Reservada' when 'llego' then 'Llegó' when 'no_llego' then 'No llegó' when 'cancelada' then 'Cancelada' else e end $$;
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

-- Si la misma persona se registra otra vez la misma noche (otro celular), el pase nuevo apunta al mismo registro: cuenta una sola vez
create table if not exists ph.alias (codigo text primary key, destino text not null, noche date not null default ph.hoy());
alter table ph.alias enable row level security;
revoke all on ph.alias from anon, authenticated, public;

-- ---------- CAJA NEGRA: copia de todo cambio y borrado (solo el superusuario la consulta) ----------
create table if not exists ph.historial (
  id bigserial primary key, hora timestamptz not null default now(), quien text not null default '', tabla text not null,
  operacion text not null, ref text not null default '', motivo text not null default '', antes jsonb, despues jsonb
);
alter table ph.historial enable row level security;
revoke all on ph.historial from anon, authenticated, public;
create or replace function ph.archivar() returns trigger language plpgsql set search_path = '' as $f$
declare ref text; a jsonb; b jsonb; q text := coalesce(nullif(current_setting('ph.quien',true),''),'(SQL directo)');
begin
  if tg_op in ('UPDATE','DELETE') then a := to_jsonb(old); end if;
  if tg_op in ('UPDATE','INSERT') then b := to_jsonb(new); end if;
  if tg_op = 'INSERT' then return new; end if;   -- las altas ya quedan en sus propias tablas
  -- el movimiento normal de la puerta (escanear entrada / marcar que llegó) no se archiva: solo cambios y borrados reales
  if tg_op = 'UPDATE' and tg_table_name = 'registros' and a->>'estado' = 'registrado' and b->>'estado' = 'entró' then return new; end if;
  if tg_op = 'UPDATE' and tg_table_name = 'reservas' and b->>'estado' = 'llego' and a->>'estado' in ('reservada','solicitud') then return new; end if;
  ref := coalesce(a->>'codigo', a->>'id', a->>'ck', a->>'rp', '');
  if current_setting('ph.privado',true) = '1' and tg_op = 'DELETE' then a := jsonb_build_object('nota','borrado por solicitud del titular: datos personales no conservados'); end if;
  if tg_op = 'UPDATE' and a = b then return new; end if;
  insert into ph.historial(quien,tabla,operacion,ref,motivo,antes,despues)
    values (q, tg_table_name, tg_op, ref, coalesce(current_setting('ph.motivo',true),''), a, b);
  return coalesce(new, old);
end $f$;
do $t$ declare x text; begin
  foreach x in array array['registros','reservas','fichas','fichas_rp','contenido','rifa'] loop
    execute format('drop trigger if exists t_archivo on ph.%I', x);
    execute format('create trigger t_archivo after update or delete on ph.%I for each row execute function ph.archivar()', x);
  end loop; end $t$;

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
    when 'rp'      then array['ping','mis','mi_pin','contenido','reserva_crear','mis_reservas','mesas_ocupadas']
    when 'gerente' then array['ping','validate','lista','report','corregir','participantes','ganador','mi_pin','clientes','cliente','cliente_nota','rps','rp_ficha','rp_nota','noche_rp','contenido','contenido_add','contenido_estado','reservas','reserva_crear','reserva_estado','reserva_editar','contenido_editar','reservas_rp','mesas_ocupadas']
    else array['ping','validate','lista','report','corregir','participantes','ganador','mi_pin','clientes','cliente','cliente_nota','rps','rp_ficha','rp_nota','noche_rp','contenido','contenido_add','contenido_estado','reservas','reserva_crear','reserva_estado','usuarios','usuario_crear','usuario_estado','usuario_pin','usuario_editar','usuario_eliminar','usuario_info','bitacora','registro_editar','registro_quitar','registro_eliminar','cliente_editar','cliente_eliminar','reserva_eliminar','contenido_eliminar','reserva_editar','contenido_editar','reservas_rp','mesas_ocupadas'] end;
  if not (p_action = any(ok_acc)) then return jsonb_build_object('ok',false,'msg','Sin permiso'); end if;
  perform set_config('ph.quien', u.usuario||' ('||u.rol||')', true);
  perform set_config('ph.motivo', left(coalesce(d->>'motivo',''),200), true);
  perform set_config('ph.privado', case when d->>'privado' = '1' then '1' else '0' end, true);

  if p_action = 'validate' then
    c := coalesce((select destino from ph.alias where codigo = c), c);
    select * into r from ph.registros where codigo = c for update;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    if r.noche <> ph.hoy() then return jsonb_build_object('ok',false,'msg','Pase de otra noche'); end if;
    if r.estado = 'entró' then
      return jsonb_build_object('ok',false,'msg','Ya usado','nombre',r.nombre,'hora',ph.hora(r.hora_entrada)); end if;
    update ph.registros set estado='entró', hora_entrada=now(), escaneo_por=u.usuario where codigo=c;
    -- si tenía reserva esa noche, queda marcada como "Llegó" sola
    update ph.reservas set estado='llego', estado_por=u.usuario, estado_hora=now(), aviso='Llegó (entrada escaneada)', aviso_por=u.usuario, aviso_hora=now()
     where noche=r.noche and ck=ph.ck(r.wa,r.nombre) and estado in ('reservada','solicitud');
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
      'reservas',coalesce((select jsonb_agg(jsonb_build_object('id',id,'noche',noche::text,'mesa',mesa,'personas',personas,'estado',estado,'consumo',consumo,'ticket',ticket) order by noche desc) from ph.reservas where ck=p_code),'[]'::jsonb),
      'historial',coalesce((select jsonb_agg(jsonb_build_object('codigo',codigo,'noche',noche::text,'estado',estado,'rp',rp,'tipo',tipo,'hora',ph.hora(hora_entrada)) order by noche desc)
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
      from ph.reservas where noche=n and estado<>'cancelada' and (estado<>'solicitud' or u.rol in ('admin','gerente'))),'[]'::jsonb));

  elsif p_action = 'reserva_crear' then
    declare v_n date; v_wa text; v_tit text; v_rp text; v_est text; v_mesa int; v_cod text; v_nac text; v_ticket text; v_i int := 0;
    begin
      if u.rol = 'hostess' then return jsonb_build_object('ok',false,'msg','Sin permiso'); end if;
      v_tit := left(trim(coalesce(d->>'titular','')),80);
      if v_tit = '' then return jsonb_build_object('ok',false,'msg','Falta el nombre del titular'); end if;
      if coalesce((d->>'personas')::int,0) not between 1 and 40 then return jsonb_build_object('ok',false,'msg','Personas: de 1 a 40'); end if;
      begin v_n := coalesce(nullif(d->>'noche',''),ph.hoy()::text)::date; exception when others then return jsonb_build_object('ok',false,'msg','Fecha no válida'); end;
      v_wa := left(regexp_replace(coalesce(d->>'telefono',''),'\D','','g'),15);
      v_nac := left(coalesce(d->>'nacimiento',''),10);
      if u.rol = 'rp' then
        -- el RP queda como dueño de la reserva (el sistema lo detecta); puede elegir una mesa LIBRE al registrar y ya no puede editarla después
        if length(v_wa) < 10 then return jsonb_build_object('ok',false,'msg','Escribe el WhatsApp a 10 dígitos'); end if;
        if d->>'acepto' is distinct from '1' then return jsonb_build_object('ok',false,'msg','Confirma que el cliente es mayor de 18 y aceptó el aviso de privacidad'); end if;
        if v_n < ph.hoy() - 1 or v_n > ph.hoy() + 45 then return jsonb_build_object('ok',false,'msg','Fecha fuera de rango'); end if;
        v_rp := u.usuario; v_est := 'reservada';
        begin v_mesa := nullif(d->>'mesa','')::int; exception when others then return jsonb_build_object('ok',false,'msg','Mesa no válida'); end;
        if v_mesa is not null and v_mesa not between 1 and 99 then return jsonb_build_object('ok',false,'msg','Mesa no válida'); end if;
        perform pg_advisory_xact_lock(hashtext('mesa'||v_n::text));
        if v_mesa is not null and exists(select 1 from ph.reservas where noche=v_n and mesa=v_mesa and estado<>'cancelada') then
          return jsonb_build_object('ok',false,'msg','Esa mesa ya está ocupada, elige otra'); end if;
      else
        v_rp := lower(left(coalesce(d->>'rp',''),30)); v_est := 'reservada'; v_mesa := nullif(d->>'mesa','')::int;
        if v_mesa is not null and exists(select 1 from ph.reservas where noche=v_n and mesa=v_mesa and estado<>'cancelada') then
          return jsonb_build_object('ok',false,'msg','Esa mesa ya está reservada'); end if;
      end if;
      if v_nac <> '' then
        begin if v_nac::date > (ph.hoy() - interval '18 years')::date then return jsonb_build_object('ok',false,'msg','El acceso es solo para mayores de 18 años'); end if;
        exception when others then return jsonb_build_object('ok',false,'msg','Fecha de nacimiento no válida'); end;
      end if;
      insert into ph.reservas(noche,mesa,titular,telefono,ck,personas,rp,hora,consumo,nota,creado_por,estado) values
        (v_n,v_mesa,v_tit,v_wa,ph.ck(left(v_wa,10),v_tit),(d->>'personas')::int,v_rp,left(coalesce(d->>'hora',''),10),
         case when u.rol='rp' then '' else left(coalesce(d->>'consumo',''),120) end,left(coalesce(d->>'nota',''),300),u.usuario,v_est)
        returning ticket into v_ticket;
      -- pase con QR: se reutiliza el registro de esa noche si ya existe; si no, se crea
      if length(v_wa) >= 10 then
        select codigo into v_cod from ph.registros where noche = v_n and ph.ck(wa,nombre) = ph.ck(left(v_wa,10),v_tit) limit 1;
        if v_cod is null then
          loop
            v_i := v_i + 1;
            v_cod := (select string_agg(substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random()*32)::int, 1), '') from generate_series(1,6));
            exit when not exists(select 1 from ph.registros where codigo = v_cod) or v_i > 20;
          end loop;
          insert into ph.registros(codigo,noche,nombre,wa,nacimiento,instagram,rp,tipo,acepta_promos)
            values (v_cod, v_n, v_tit, left(v_wa,10), v_nac, left(trim(coalesce(d->>'instagram','')),40), v_rp, case when u.rol='rp' then 'rp' else 'reserva' end,
                    coalesce(d->>'promos','') = '1');
        end if;
      end if;
      perform ph.log(u.usuario,'reserva_crear',v_tit||' · mesa '||coalesce(v_mesa::text,'-'));
      return jsonb_build_object('ok',true,'ticket',v_ticket,'codigo',v_cod,'noche',v_n::text);
    end;

  elsif p_action = 'mesas_ocupadas' then   -- solo números de mesa: el RP no ve nombres de otros clientes
    begin n := coalesce(nullif(p_noche,''),ph.hoy()::text)::date; exception when others then n := ph.hoy(); end;
    return jsonb_build_object('ok',true,'noche',n::text,'mesas',coalesce((select jsonb_agg(distinct mesa) from ph.reservas where noche=n and mesa is not null and estado<>'cancelada'),'[]'::jsonb));

  elsif p_action = 'mis_reservas' then   -- el RP ve solo lo que él creó, sin teléfono
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('id',id,'noche',noche::text,'titular',titular,'personas',personas,'estado',estado,'mesa',mesa,'ticket',ticket,'aviso',aviso,'aviso_por',aviso_por,'aviso_hora',to_char(aviso_hora at time zone 'America/Mexico_City','DD/MM HH24:MI'),
        'codigo',(select codigo from ph.registros g where g.noche = ph.reservas.noche and ph.ck(g.wa,g.nombre) = ph.reservas.ck limit 1)) order by noche desc, titular)
      from ph.reservas where lower(rp)=u.usuario and creado_por=u.usuario and noche >= ph.hoy() - 7),'[]'::jsonb));

  elsif p_action = 'reservas_rp' then   -- admin/gerente: lo que han registrado los RP (últimos 14 días y próximos), con su estatus
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('id',id,'noche',noche::text,'rp',rp,'titular',titular,'personas',personas,'mesa',mesa,'estado',estado,'telefono',telefono,
        'aviso',aviso,'aviso_por',aviso_por,'aviso_hora',to_char(aviso_hora at time zone 'America/Mexico_City','DD/MM HH24:MI'),
        'entro',exists(select 1 from ph.registros g where g.noche=ph.reservas.noche and ph.ck(g.wa,g.nombre)=ph.reservas.ck and g.estado='entró')) order by noche desc, rp, titular)
      from ph.reservas where rp<>'' and creado_por<>'' and noche >= ph.hoy()-14 and (coalesce(p_code,'')='' or lower(rp)=lower(p_code))),'[]'::jsonb));

  elsif p_action = 'reserva_estado' then
    if coalesce(d->>'estado','') not in ('solicitud','reservada','llego','no_llego','cancelada') then return jsonb_build_object('ok',false,'msg','Estado no válido'); end if;
    if d->>'estado' = 'cancelada' and u.rol = 'hostess' then return jsonb_build_object('ok',false,'msg','Sin permiso'); end if;
    update ph.reservas set estado=d->>'estado', estado_por=u.usuario, estado_hora=now(), aviso=ph.lbl_est(d->>'estado'), aviso_por=u.usuario, aviso_hora=now()
     where id=(d->>'id')::bigint and (noche=ph.hoy() or u.rol in ('admin','gerente'));
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    perform ph.log(u.usuario,'reserva_estado',(d->>'id')||' → '||(d->>'estado'));
    return jsonb_build_object('ok',true);

  elsif p_action = 'noche_rp' then   -- lista de una noche (de un RP, '-' = sin RP, vacío = todos)
    begin n := coalesce(nullif(p_noche,''),ph.hoy()::text)::date; exception when others then n := ph.hoy(); end;
    return jsonb_build_object('ok',true,'noche',n::text,'lista',coalesce((select jsonb_agg(jsonb_build_object('codigo',rg.codigo,'ck',ph.ck(rg.wa,rg.nombre),'nombre',rg.nombre,'estado',rg.estado,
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

  -- ================= EDITAR Y ELIMINAR (la copia de lo anterior queda en ph.historial) =================
  elsif p_action = 'registro_quitar' then   -- quita la entrada pero conserva todos los datos
    select * into r from ph.registros where codigo = c for update;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    update ph.registros set estado='registrado', hora_entrada=null, marcado='', escaneo_por='' where codigo=c;
    update ph.reservas set estado=case when estado='llego' then 'reservada' else estado end, aviso='Entrada quitada', aviso_por=u.usuario, aviso_hora=now() where noche=r.noche and ck=ph.ck(r.wa,r.nombre);
    perform ph.log(u.usuario,'entrada_quitada',r.nombre||' ('||c||')');
    return jsonb_build_object('ok',true);

  elsif p_action = 'registro_eliminar' then   -- borra la entrada y la información de ese registro
    delete from ph.registros where codigo = c returning * into r;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    update ph.reservas set aviso='Registro eliminado', aviso_por=u.usuario, aviso_hora=now() where noche=r.noche and ck=ph.ck(r.wa,r.nombre);
    perform ph.log(u.usuario,'registro_eliminado',r.nombre||' ('||c||')');
    return jsonb_build_object('ok',true);

  elsif p_action = 'registro_editar' then
    select * into r from ph.registros where codigo = c for update;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    if d ? 'nombre' and trim(d->>'nombre') = '' then return jsonb_build_object('ok',false,'msg','El nombre no puede quedar vacío'); end if;
    update ph.registros set
      nombre = case when d ? 'nombre' then left(trim(d->>'nombre'),80) else nombre end,
      wa = case when d ? 'wa' then left(regexp_replace(coalesce(d->>'wa',''),'\D','','g'),15) else wa end,
      nacimiento = case when d ? 'nacimiento' then left(coalesce(d->>'nacimiento',''),10) else nacimiento end,
      instagram = case when d ? 'instagram' then left(trim(coalesce(d->>'instagram','')),40) else instagram end,
      rp = case when d ? 'rp' then left(lower(trim(coalesce(d->>'rp',''))),30) else rp end,
      acepta_promos = case when d ? 'promos' then coalesce((d->>'promos')::boolean,acepta_promos) else acepta_promos end,
      noche = case when coalesce(d->>'noche','') ~ '^\d{4}-\d\d-\d\d$' then (d->>'noche')::date else noche end
     where codigo = c;
    perform ph.log(u.usuario,'registro_editado',r.nombre||' ('||c||')');
    return jsonb_build_object('ok',true);

  elsif p_action = 'cliente_editar' then   -- datos de la persona en todos sus registros (p_code = ck)
    if not exists(select 1 from ph.registros where ph.ck(wa,nombre) = p_code) then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    if d ? 'nombre' and trim(d->>'nombre') = '' then return jsonb_build_object('ok',false,'msg','El nombre no puede quedar vacío'); end if;
    declare nuevo text; v_n text; v_w text;
    begin
      select coalesce(nullif(trim(d->>'nombre'),''), max(nombre)), case when d ? 'wa' then regexp_replace(coalesce(d->>'wa',''),'\D','','g') else max(wa) end
        into v_n, v_w from ph.registros where ph.ck(wa,nombre) = p_code;
      update ph.registros set nombre = left(v_n,80), wa = left(v_w,15),
        nacimiento = case when d ? 'nacimiento' then left(coalesce(d->>'nacimiento',''),10) else nacimiento end,
        instagram = case when d ? 'instagram' then left(trim(coalesce(d->>'instagram','')),40) else instagram end,
        rp = case when d ? 'rp' then left(lower(trim(coalesce(d->>'rp',''))),30) else rp end,
        acepta_promos = case when d ? 'promos' then coalesce((d->>'promos')::boolean,acepta_promos) else acepta_promos end
       where ph.ck(wa,nombre) = p_code;
      nuevo := ph.ck(left(v_w,15), left(v_n,80));
      if nuevo <> p_code then
        update ph.reservas set ck = nuevo where ck = p_code;
        if exists(select 1 from ph.fichas where ck = nuevo) then delete from ph.fichas where ck = p_code;
        else update ph.fichas set ck = nuevo where ck = p_code; end if;
      end if;
      if d ? 'etiqueta' or d ? 'nota' then
        insert into ph.fichas(ck,etiqueta,nota,editado_por,editado) values (nuevo,left(coalesce(d->>'etiqueta',''),30),left(coalesce(d->>'nota',''),300),u.usuario,now())
          on conflict (ck) do update set etiqueta = case when d ? 'etiqueta' then excluded.etiqueta else ph.fichas.etiqueta end,
            nota = case when d ? 'nota' then excluded.nota else ph.fichas.nota end, editado_por=excluded.editado_por, editado=excluded.editado;
      end if;
      perform ph.log(u.usuario,'cliente_editado',v_n);
      return jsonb_build_object('ok',true,'ck',nuevo);
    end;

  elsif p_action = 'cliente_eliminar' then   -- borra a la persona: sus registros y su ficha (las reservas quedan sin sus datos personales)
    if not exists(select 1 from ph.registros where ph.ck(wa,nombre) = p_code) then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    update ph.reservas set titular = case when d->>'privado'='1' then '(eliminado)' else titular end, telefono = case when d->>'privado'='1' then '' else telefono end, ck = ''
     where ck = p_code;
    delete from ph.fichas where ck = p_code;
    delete from ph.registros where ph.ck(wa,nombre) = p_code;
    perform ph.log(u.usuario,'cliente_eliminado',left(p_code,6));
    return jsonb_build_object('ok',true);

  elsif p_action = 'reserva_editar' then
    if not exists(select 1 from ph.reservas where id = (d->>'id')::bigint) then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    if d ? 'titular' and trim(d->>'titular') = '' then return jsonb_build_object('ok',false,'msg','Falta el nombre del titular'); end if;
    if coalesce(d->>'estado','reservada') not in ('solicitud','reservada','llego','no_llego','cancelada') then return jsonb_build_object('ok',false,'msg','Estado no válido'); end if;
    perform pg_advisory_xact_lock(hashtext('mesa-editar'));
    if nullif(d->>'mesa','') is not null and coalesce(d->>'estado','') <> 'cancelada' and exists(
         select 1 from ph.reservas x where x.id <> (d->>'id')::bigint and x.mesa = (d->>'mesa')::int and x.estado <> 'cancelada'
           and x.noche = coalesce(case when coalesce(d->>'noche','') ~ '^\d{4}-\d\d-\d\d$' then (d->>'noche')::date end, (select noche from ph.reservas where id = (d->>'id')::bigint))) then
      return jsonb_build_object('ok',false,'msg','Esa mesa ya está ocupada esa noche'); end if;
    update ph.reservas set
      titular = case when d ? 'titular' then left(trim(d->>'titular'),80) else titular end,
      telefono = case when d ? 'telefono' then left(regexp_replace(coalesce(d->>'telefono',''),'\D','','g'),15) else telefono end,
      mesa = case when d ? 'mesa' then nullif(d->>'mesa','')::int else mesa end,
      personas = case when d ? 'personas' then greatest(1,least(60,coalesce(nullif(d->>'personas','')::int,1))) else personas end,
      hora = case when d ? 'hora' then left(coalesce(d->>'hora',''),20) else hora end,
      consumo = case when d ? 'consumo' then left(coalesce(d->>'consumo',''),120) else consumo end,
      nota = case when d ? 'nota' then left(coalesce(d->>'nota',''),300) else nota end,
      rp = case when d ? 'rp' then left(lower(trim(coalesce(d->>'rp',''))),30) else rp end,
      noche = case when coalesce(d->>'noche','') ~ '^\d{4}-\d\d-\d\d$' then (d->>'noche')::date else noche end,
      estado = coalesce(d->>'estado',estado),
      aviso = case when d ? 'estado' and d->>'estado' <> estado then ph.lbl_est(d->>'estado') else 'Datos editados' end,
      aviso_por = u.usuario, aviso_hora = now()
     where id = (d->>'id')::bigint;
    update ph.reservas set ck = ph.ck(telefono,titular) where id = (d->>'id')::bigint;
    perform ph.log(u.usuario,'reserva_editada',d->>'id');
    return jsonb_build_object('ok',true);

  elsif p_action = 'reserva_eliminar' then
    if exists(select 1 from ph.reservas where id=(d->>'id')::bigint and rp<>'') then   -- con RP: se queda como "Eliminada" (sin teléfono ni nota) para que el RP vea qué pasó
      update ph.reservas set estado='cancelada', telefono='', ck='', nota='', aviso='Eliminada', aviso_por=u.usuario, aviso_hora=now() where id=(d->>'id')::bigint;
    else
      delete from ph.reservas where id = (d->>'id')::bigint;
      if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    end if;
    perform ph.log(u.usuario,'reserva_eliminada',d->>'id');
    return jsonb_build_object('ok',true);

  elsif p_action = 'contenido_editar' then
    update ph.contenido set titulo = case when d ? 'titulo' then left(trim(d->>'titulo'),80) else titulo end,
      texto = case when d ? 'texto' then left(coalesce(d->>'texto',''),600) else texto end,
      url = case when d ? 'url' then left(trim(d->>'url'),500) else url end,
      desde = case when d ? 'desde' then nullif(d->>'desde','')::date else desde end,
      hasta = case when d ? 'hasta' then nullif(d->>'hasta','')::date else hasta end
     where id = (d->>'id')::bigint;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    perform ph.log(u.usuario,'contenido_editado',d->>'id');
    return jsonb_build_object('ok',true);

  elsif p_action = 'contenido_eliminar' then
    delete from ph.contenido where id = (d->>'id')::bigint;
    if not found then return jsonb_build_object('ok',false,'msg','No existe'); end if;
    perform ph.log(u.usuario,'contenido_eliminado',d->>'id');
    return jsonb_build_object('ok',true);


  elsif p_action = 'mi_pin' then
    if coalesce(d->>'pin','') !~ '^[0-9]{6}$' then return jsonb_build_object('ok',false,'msg','El PIN debe tener 6 dígitos'); end if;
    update ph.usuarios set pin_hash = ph.h(salt||':'||usuario||':'||(d->>'pin')) where id = u.id;
    perform ph.log(u.usuario,'cambio_pin','');
    return jsonb_build_object('ok',true);

  elsif p_action = 'usuarios' then
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('usuario',usuario,'nombre',nombre,'rol',rol,'activo',activo,'principal',(id=(select min(x.id) from ph.usuarios x where x.rol='admin'))) order by rol, nombre) from ph.usuarios),'[]'::jsonb));

  elsif p_action = 'usuario_crear' then
    if d->>'rol' not in ('gerente','rp','hostess') then return jsonb_build_object('ok',false,'msg','Rol no permitido'); end if;
    if coalesce(d->>'usuario','') !~ '^[a-z0-9_]{3,24}$' then return jsonb_build_object('ok',false,'msg','Usuario: 3 a 24 letras minúsculas, números o _'); end if;
    if exists(select 1 from ph.usuarios where usuario = lower(d->>'usuario')) then return jsonb_build_object('ok',false,'msg','Ese usuario ya existe'); end if;
    if coalesce(d->>'pin','') !~ '^[0-9]{6}$' then return jsonb_build_object('ok',false,'msg','El PIN debe tener 6 dígitos'); end if;
    if coalesce(trim(d->>'nombre'),'') = '' then return jsonb_build_object('ok',false,'msg','Falta el nombre'); end if;
    perform ph.nuevo_usuario(d->>'usuario', d->>'nombre', d->>'rol', d->>'pin');
    perform ph.log(u.usuario,'usuario_crear',(d->>'usuario')||' · '||(d->>'rol'));
    return jsonb_build_object('ok',true);

  elsif p_action = 'usuario_info' then
    declare w ph.usuarios; un text := lower(coalesce(p_code,''));
    begin
      select * into w from ph.usuarios where usuario = un;
      if not found then return jsonb_build_object('ok',false,'msg','No se encontró a la persona'); end if;
      return jsonb_build_object('ok',true,
        'usuario',w.usuario,'nombre',w.nombre,'rol',w.rol,'activo',w.activo,
        'creado',to_char(w.creado at time zone 'America/Mexico_City','DD/MM/YYYY'),
        'ultimo_login',(select to_char(max(hora) at time zone 'America/Mexico_City','DD/MM/YYYY HH24:MI') from ph.bitacora where quien=un and accion='login'),
        'ultima_accion',(select to_char(max(hora) at time zone 'America/Mexico_City','DD/MM/YYYY HH24:MI') from ph.bitacora where quien=un and accion<>'login'),
        'reg',(select count(*) from ph.registros where lower(rp)=un),
        'ent',(select count(*) from ph.registros where lower(rp)=un and estado='entró'),
        'noches',case when w.rol='rp' then coalesce((select jsonb_agg(jsonb_build_object('noche',nn::text,'reg',a,'ent',b) order by nn desc) from
           (select noche nn, count(*) a, count(*) filter (where estado='entró') b from ph.registros where lower(rp)=un group by 1 order by 1 desc limit 12) t),'[]'::jsonb) else '[]'::jsonb end,
        'reservas',case when w.rol in ('rp','gerente','admin') then coalesce((select jsonb_agg(jsonb_build_object('noche',noche::text,'mesa',mesa,'titular',titular,'personas',personas,'estado',estado) order by noche desc, id desc) from
           (select * from ph.reservas where lower(rp)=un or lower(creado_por)=un order by noche desc, id desc limit 15) r),'[]'::jsonb) else '[]'::jsonb end,
        'escaneos',(select count(*) from ph.registros where escaneo_por=un),
        'escaneos_noches',coalesce((select jsonb_agg(jsonb_build_object('noche',nn::text,'n',a) order by nn desc) from
           (select noche nn, count(*) a from ph.registros where escaneo_por=un group by 1 order by 1 desc limit 12) t),'[]'::jsonb),
        'actividad',coalesce((select jsonb_agg(jsonb_build_object('hora',to_char(hora at time zone 'America/Mexico_City','DD/MM HH24:MI'),'accion',accion,'detalle',detalle) order by id desc) from
           (select * from ph.bitacora where quien=un and accion<>'login' order by id desc limit 25) b),'[]'::jsonb));
    end;

  elsif p_action = 'usuario_estado' then
    if lower(d->>'usuario') = (select usuario from ph.usuarios where rol='admin' order by id limit 1) and u.usuario <> lower(d->>'usuario') then return jsonb_build_object('ok',false,'msg','Solo el administrador principal puede cambiar esa cuenta'); end if;
    if lower(d->>'usuario') = u.usuario then return jsonb_build_object('ok',false,'msg','No puedes desactivar tu propia cuenta'); end if;
    if not coalesce((d->>'activo')::boolean,true) and not exists(select 1 from ph.usuarios where rol='admin' and activo and usuario <> lower(d->>'usuario')) then return jsonb_build_object('ok',false,'msg','Debe quedar al menos un administrador activo'); end if;
    update ph.usuarios set activo = coalesce((d->>'activo')::boolean,true) where usuario = lower(d->>'usuario');
    if not found then return jsonb_build_object('ok',false,'msg','No se encontró a la persona'); end if;
    if not coalesce((d->>'activo')::boolean,true) then delete from ph.sesiones where usuario_id = (select id from ph.usuarios where usuario = lower(d->>'usuario')); end if;
    perform ph.log(u.usuario,'usuario_estado',(d->>'usuario')||' → '||(d->>'activo'));
    return jsonb_build_object('ok',true);

  elsif p_action = 'usuario_pin' then
    if lower(d->>'usuario') = (select usuario from ph.usuarios where rol='admin' order by id limit 1) and u.usuario <> lower(d->>'usuario') then return jsonb_build_object('ok',false,'msg','Solo el administrador principal puede cambiar esa cuenta'); end if;
    if coalesce(d->>'pin','') !~ '^[0-9]{6}$' then return jsonb_build_object('ok',false,'msg','El PIN debe tener 6 dígitos'); end if;
    update ph.usuarios set pin_hash = ph.h(salt||':'||usuario||':'||(d->>'pin')) where usuario = lower(d->>'usuario');
    if not found then return jsonb_build_object('ok',false,'msg','No se encontró a la persona'); end if;
    if lower(d->>'usuario') <> u.usuario then delete from ph.sesiones where usuario_id = (select id from ph.usuarios where usuario = lower(d->>'usuario')); end if;
    delete from ph.intentos where usuario = lower(d->>'usuario');
    perform ph.log(u.usuario,'usuario_pin',d->>'usuario');
    return jsonb_build_object('ok',true);

  elsif p_action = 'usuario_editar' then
    if lower(d->>'usuario') = (select usuario from ph.usuarios where rol='admin' order by id limit 1) and u.usuario <> lower(d->>'usuario') then return jsonb_build_object('ok',false,'msg','Solo el administrador principal puede cambiar esa cuenta'); end if;
    if coalesce(trim(d->>'nombre'),'') = '' then return jsonb_build_object('ok',false,'msg','Falta el nombre'); end if;
    if d->>'rol' not in ('admin','gerente','rp','hostess') then return jsonb_build_object('ok',false,'msg','Rol no permitido'); end if;
    if (select rol from ph.usuarios where usuario = lower(d->>'usuario')) = 'admin' and d->>'rol' <> 'admin'
       and not exists(select 1 from ph.usuarios where rol='admin' and activo and usuario <> lower(d->>'usuario')) then
      return jsonb_build_object('ok',false,'msg','Debe quedar al menos un administrador activo'); end if;
    if lower(d->>'usuario') = u.usuario and d->>'rol' <> u.rol then return jsonb_build_object('ok',false,'msg','No puedes cambiar tu propio rol'); end if;
    update ph.usuarios set nombre = left(trim(d->>'nombre'),60), rol = d->>'rol' where usuario = lower(d->>'usuario');
    if not found then return jsonb_build_object('ok',false,'msg','No se encontró a la persona'); end if;
    if lower(d->>'usuario') <> u.usuario then delete from ph.sesiones where usuario_id = (select id from ph.usuarios where usuario = lower(d->>'usuario')); end if;
    perform ph.log(u.usuario,'usuario_editar',(d->>'usuario')||' · '||(d->>'rol'));
    return jsonb_build_object('ok',true);

  elsif p_action = 'usuario_eliminar' then
    if lower(d->>'usuario') = (select usuario from ph.usuarios where rol='admin' order by id limit 1) and u.usuario <> lower(d->>'usuario') then return jsonb_build_object('ok',false,'msg','Solo el administrador principal puede cambiar esa cuenta'); end if;
    if lower(d->>'usuario') = u.usuario then return jsonb_build_object('ok',false,'msg','No puedes eliminar tu propia cuenta'); end if;
    if (select rol from ph.usuarios where usuario = lower(d->>'usuario')) = 'admin'
       and not exists(select 1 from ph.usuarios where rol='admin' and activo and usuario <> lower(d->>'usuario')) then
      return jsonb_build_object('ok',false,'msg','Debe quedar al menos un administrador activo'); end if;
    delete from ph.usuarios where usuario = lower(d->>'usuario');
    if not found then return jsonb_build_object('ok',false,'msg','No se encontró a la persona'); end if;
    perform ph.log(u.usuario,'usuario_eliminar',d->>'usuario');
    return jsonb_build_object('ok',true);

  elsif p_action = 'bitacora' then
    return jsonb_build_object('ok',true,'lista',coalesce((select jsonb_agg(jsonb_build_object('hora',to_char(hora at time zone 'America/Mexico_City','DD/MM HH24:MI'),'quien',quien,'accion',accion,'detalle',detalle) order by id desc)
      from (select * from ph.bitacora order by id desc limit 80) b),'[]'::jsonb));
  end if;
  return jsonb_build_object('ok',true,'ping',true,'rol',u.rol,'nombre',u.nombre,'usuario',u.usuario);
end $$;
revoke all on function public.ph_api(text,text,text,text,text,text,text,jsonb) from public;
grant execute on function public.ph_api(text,text,text,text,text,text,text,jsonb) to anon, authenticated;
