-- Track Record system : LICENCE LOCK (run once in Supabase > SQL Editor, after supabase-setup.sql)
-- Safe to run again. Until you add a licence date (see licence-commands.sql) nothing is locked.

create table if not exists ed_license(
  id int primary key default 1 check (id=1),
  paid_until date not null,
  grace_days int not null default 15,
  msg text not null default '');
alter table ed_license enable row level security;
revoke all on ed_license from anon, authenticated;

-- state: ok (more than 7 days left) / warn (7 days or less) / grace (expired, still working) / locked
create or replace function ed_lic() returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare l ed_license; d int; s text;
begin
  select * into l from ed_license where id=1;
  if not found then return jsonb_build_object('s','ok','m',''); end if;
  d := l.paid_until - (now() at time zone 'Africa/Djibouti')::date;
  s := case when d>7 then 'ok' when d>=0 then 'warn' when d>=-l.grace_days then 'grace' else 'locked' end;
  return jsonb_build_object('s',s,'d',d,'g',l.grace_days+d,'m',l.msg,'u',l.paid_until);
end $$;
revoke all on function ed_lic() from public, anon, authenticated;

create or replace function ed_status() returns jsonb
language sql security definer set search_path = public, extensions as $$
  select jsonb_build_object('accounts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'pos',pos) order by name) from ed_accounts),'[]'::jsonb),'lic',ed_lic()) $$;

create or replace function ed_login(p_id text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin
  select * into a from ed_accounts where id=p_id;
  if not found then raise exception 'wrong'; end if;
  if a.locked_until is not null and a.locked_until>now() then raise exception 'locked'; end if;
  if a.pin_hash = crypt(p_pin,a.pin_hash) then
    -- licence expired: nobody can sign in (admin included)
    if ed_lic()->>'s'='locked' then raise exception 'licence'; end if;
    update ed_accounts set fails=0, locked_until=null where id=a.id;
    return jsonb_build_object('token',ed_mk(a.id),'me',jsonb_build_object('id',a.id,'name',a.name,'pos',a.pos,'role',a.role),'lic',ed_lic());
  end if;
  update ed_accounts set locked_until=case when fails+1>=5 then now()+interval '30 seconds' else null end,
    fails=case when fails+1>=5 then 0 else fails+1 end where id=a.id;
  return jsonb_build_object('error','wrong');
end $$;

create or replace function ed_pull(tok text, p_since timestamptz default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts; recs jsonb; rl jsonb; ac jsonb; mx timestamptz;
begin
  a := ed_who(tok); if a.id is null then raise exception 'auth'; end if;
  if ed_lic()->>'s'='locked' then raise exception 'licence'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'d',deleted,'data',data)),'[]'::jsonb), max(updated_at)
    into recs, mx from ed_records where p_since is null or updated_at>p_since-interval '5 seconds';
  select data into rl from ed_rule where id=1;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'pos',pos,'role',role) order by name),'[]'::jsonb) into ac from ed_accounts;
  return jsonb_build_object('recs',recs,'rule',rl,'accounts',ac,'since',coalesce(mx,p_since),'me',jsonb_build_object('id',a.id,'name',a.name,'pos',a.pos,'role',a.role),'lic',ed_lic());
end $$;

-- locked = nobody can sign in, read, save, delete or change anything
create or replace function ed_push(tok text, p_up jsonb default '[]', p_del jsonb default '[]') returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts; r jsonb; i text;
begin
  a := ed_who(tok); if a.id is null then raise exception 'auth'; end if;
  if ed_lic()->>'s'='locked' then raise exception 'licence'; end if;
  if a.role='guest' then raise exception 'read only'; end if;
  for r in select * from jsonb_array_elements(p_up) loop
    if not exists(select 1 from ed_records where id=r->>'id') and coalesce(trim(r->>'tel'),'')='' then raise exception 'phone required'; end if;
    insert into ed_records(id,data,by_name) values(r->>'id',r,coalesce(r->>'by',a.name))
    on conflict(id) do update set data=excluded.data, by_name=coalesce(excluded.by_name,ed_records.by_name), deleted=false, updated_at=clock_timestamp()
      where ed_records.deleted=false or a.role='admin';
  end loop;
  for i in select jsonb_array_elements_text(p_del) loop
    update ed_records set deleted=true, updated_at=clock_timestamp()
      where id=i and (a.role='admin' or by_name=a.name);
  end loop;
end $$;

create or replace function ed_clear(tok text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin a:=ed_who(tok); if a.role is distinct from 'admin' then raise exception 'admin only'; end if;
  if ed_lic()->>'s'='locked' then raise exception 'licence'; end if;
  update ed_records set deleted=true, updated_at=clock_timestamp() where not deleted; end $$;

create or replace function ed_rule_set(tok text, p_rule jsonb) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin a:=ed_who(tok); if a.role is distinct from 'admin' then raise exception 'admin only'; end if;
  if ed_lic()->>'s'='locked' then raise exception 'licence'; end if;
  insert into ed_rule values(1,p_rule) on conflict(id) do update set data=excluded.data; end $$;

grant execute on function ed_status(), ed_login(text,text), ed_pull(text,timestamptz), ed_push(text,jsonb,jsonb),
  ed_clear(text), ed_rule_set(text,jsonb) to anon, authenticated;
