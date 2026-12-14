-- Límite de registros por origen (frena bots que llenen la base de registros falsos)
create table if not exists ph.rl (ip text not null, t timestamptz not null default now());
create index if not exists rl_ip_t on ph.rl (ip, t);
alter table ph.rl enable row level security;
revoke all on ph.rl from anon, authenticated, public;

create or replace function public.ph_registrar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare c text := ph.cod(p->>'codigo'); n date; nom text := left(trim(coalesce(p->>'nombre','')),80); orig text := '';
begin
  begin orig := left(trim(split_part(coalesce((current_setting('request.headers', true))::json->>'x-forwarded-for',''), ',', 1)),64); exception when others then orig := ''; end;
  if random() < 0.02 then delete from ph.rl where t < now() - interval '1 day'; end if;
  if (select count(*) from ph.rl where t > now() - interval '10 minutes') >= 600
     or (orig <> '' and (select count(*) from ph.rl x where x.ip = orig and t > now() - interval '10 minutes') >= 60) then
    return jsonb_build_object('ok',false,'msg','Muchos intentos. Espera unos minutos e inténtalo de nuevo.'); end if;
  insert into ph.rl(ip) values (orig);
  if length(c) < 4 then return jsonb_build_object('ok',false,'msg','Código inválido'); end if;
  if nom = '' then return jsonb_build_object('ok',false,'msg','Falta el nombre'); end if;
  begin n := coalesce((p->>'noche')::date, ph.hoy()); exception when others then n := ph.hoy(); end;
  if n < ph.hoy() - 1 or n > ph.hoy() + 45 then n := ph.hoy(); end if;
  -- ¿ya se registró esa persona esa noche (otro celular, o la registró un RP)? el pase nuevo se enlaza al mismo registro
  if length(regexp_replace(coalesce(p->>'wa',''),'[^0-9]','','g')) >= 10 then
    select g.codigo into orig from ph.registros g where g.noche = n and ph.ck(g.wa,g.nombre) = ph.ck(left(regexp_replace(coalesce(p->>'wa',''),'[^0-9]','','g'),10), nom) limit 1;
    if orig is not null and orig <> '' and orig <> c then
      insert into ph.alias(codigo,destino,noche) values (c, orig, n) on conflict (codigo) do nothing;
      return jsonb_build_object('ok',true,'dup',true);
    end if;
  end if;
  insert into ph.registros(codigo,noche,nombre,wa,nacimiento,instagram,rp,tipo,acepta_promos)
  values (c, n, nom, left(regexp_replace(coalesce(p->>'wa',''),'[^0-9]','','g'),10), left(coalesce(p->>'nac',''),10),
          left(coalesce(p->>'ig',''),40), lower(left(coalesce(p->>'rrpp',''),40)),
          left(coalesce(nullif(p->>'tipo',''),'web'),12), coalesce((p->>'acepta_promos')::boolean,false))
  on conflict (codigo) do nothing;
  if not found then return jsonb_build_object('ok',true,'dup',true); end if;
  -- ¿pidió mesa? entra directo como reservada (la ubicación puede cambiar; el gerente la ajusta)
  if jsonb_typeof(p->'mesa') = 'object' then
    insert into ph.reservas(noche,titular,telefono,ck,personas,rp,nota,estado)
    values (n, nom, left(regexp_replace(coalesce(p->>'wa',''),'[^0-9]','','g'),10),
            ph.ck(left(regexp_replace(coalesce(p->>'wa',''),'[^0-9]','','g'),10), nom),
            greatest(1,least(60,coalesce(nullif(p->'mesa'->>'personas','')::int,4))),
            lower(left(coalesce(p->>'rrpp',''),40)), left(coalesce(p->'mesa'->>'nota',''),300), 'reservada');
  end if;
  return jsonb_build_object('ok',true);
end $$;
revoke all on function public.ph_registrar(jsonb) from public;
grant execute on function public.ph_registrar(jsonb) to anon, authenticated;
