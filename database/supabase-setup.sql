-- Track Record system : database setup (run once in Supabase > SQL Editor)
create extension if not exists pgcrypto with schema extensions;

create table if not exists ed_accounts(
  id text primary key, name text not null, pos text not null default '',
  role text not null check (role in ('admin','staff')), pin_hash text not null,
  fails int not null default 0, locked_until timestamptz);
create table if not exists ed_records(
  id text primary key, data jsonb not null, by_name text,
  deleted boolean not null default false, updated_at timestamptz not null default clock_timestamp());
create index if not exists ed_records_upd on ed_records(updated_at);
create table if not exists ed_rule(id int primary key default 1 check (id=1), data jsonb not null);
create table if not exists ed_sessions(
  token text primary key, account_id text not null references ed_accounts(id) on delete cascade,
  expires timestamptz not null);

alter table ed_accounts drop constraint if exists ed_accounts_role_check;
alter table ed_accounts add constraint ed_accounts_role_check check (role in ('admin','staff','guest'));

-- nobody can read or write tables directly; only the functions below
alter table ed_accounts enable row level security;
alter table ed_records enable row level security;
alter table ed_rule enable row level security;
alter table ed_sessions enable row level security;
revoke all on ed_accounts, ed_records, ed_rule, ed_sessions from anon, authenticated;

create or replace function ed_who(tok text) returns ed_accounts
language sql security definer set search_path = public, extensions as $$
  select a.* from ed_sessions s join ed_accounts a on a.id=s.account_id
  where s.token=tok and s.expires>now() $$;

create or replace function ed_mk(aid text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare t text := encode(gen_random_bytes(24),'hex');
begin delete from ed_sessions where expires<now();
  insert into ed_sessions values(t,aid,now()+interval '12 hours'); return t; end $$;

create or replace function ed_status() returns jsonb
language sql security definer set search_path = public, extensions as $$
  select jsonb_build_object('accounts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'pos',pos,'role',role) order by name) from ed_accounts where role<>'academic'),'[]'::jsonb)) $$;

create or replace function ed_setup(p_name text, p_pos text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare aid text := encode(gen_random_bytes(6),'hex');
begin
  if exists(select 1 from ed_accounts) then raise exception 'already set up'; end if;
  if p_pin !~ '^[A-Za-z0-9]{4,12}$' or coalesce(trim(p_name),'')='' then raise exception 'bad input'; end if;
  insert into ed_accounts values(aid,trim(p_name),trim(p_pos),'admin',crypt(p_pin,gen_salt('bf',8)));
  return jsonb_build_object('token',ed_mk(aid),'me',jsonb_build_object('id',aid,'name',trim(p_name),'pos',trim(p_pos),'role','admin'));
end $$;

create or replace function ed_login(p_id text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin
  select * into a from ed_accounts where id=p_id;
  if not found then raise exception 'wrong'; end if;
  if a.locked_until is not null and a.locked_until>now() then raise exception 'locked'; end if;
  if a.pin_hash = crypt(p_pin,a.pin_hash) then
    update ed_accounts set fails=0, locked_until=null where id=a.id;
    return jsonb_build_object('token',ed_mk(a.id),'me',jsonb_build_object('id',a.id,'name',a.name,'pos',a.pos,'role',a.role));
  end if;
  update ed_accounts set locked_until=case when fails+1>=5 then now()+interval '30 seconds' else null end,
    fails=case when fails+1>=5 then 0 else fails+1 end where id=a.id;
  -- commit the failure counter: raise returns a JSON error instead of rolling back
  return jsonb_build_object('error','wrong');
end $$;

create or replace function ed_logout(tok text) returns void
language sql security definer set search_path = public, extensions as $$
  delete from ed_sessions where token=tok $$;

-- pull everything that changed after p_since (null = everything)
create or replace function ed_pull(tok text, p_since timestamptz default null) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts; recs jsonb; rl jsonb; ac jsonb; mx timestamptz;
begin
  a := ed_who(tok); if a.id is null then raise exception 'auth'; end if;
  if a.role='academic' then raise exception 'no access'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'d',deleted,'data',data)),'[]'::jsonb), max(updated_at)
    into recs, mx from ed_records where p_since is null or updated_at>p_since-interval '5 seconds';
  select data into rl from ed_rule where id=1;
  select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',name,'pos',pos,'role',role) order by name),'[]'::jsonb) into ac from ed_accounts;
  return jsonb_build_object('recs',recs,'rule',rl,'accounts',ac,'since',coalesce(mx,p_since),'me',jsonb_build_object('id',a.id,'name',a.name,'pos',a.pos,'role',a.role));
end $$;

-- save or delete records. staff may add/update any record, delete only their own; admin may delete anything
create or replace function ed_push(tok text, p_up jsonb default '[]', p_del jsonb default '[]') returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts; r jsonb; i text;
begin
  a := ed_who(tok); if a.id is null then raise exception 'auth'; end if;
  if a.role in ('guest','academic') then raise exception 'read only'; end if;
  for r in select * from jsonb_array_elements(p_up) loop
    -- a NEW record must carry the professor phone number (older records can still be updated without one)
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
  update ed_records set deleted=true, updated_at=clock_timestamp() where not deleted; end $$;

create or replace function ed_rule_set(tok text, p_rule jsonb) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin a:=ed_who(tok); if a.role is distinct from 'admin' then raise exception 'admin only'; end if;
  insert into ed_rule values(1,p_rule) on conflict(id) do update set data=excluded.data; end $$;

-- p_id null/empty = new account. p_pin empty on edit = keep old PIN.
create or replace function ed_acct_save(tok text, p_id text, p_name text, p_pos text, p_role text, p_pin text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts; old ed_accounts;
begin
  a:=ed_who(tok); if a.role is distinct from 'admin' then raise exception 'admin only'; end if;
  if coalesce(trim(p_name),'')='' or p_role not in ('admin','staff','guest') then raise exception 'bad input'; end if;
  if coalesce(p_id,'')='' then
    if p_pin !~ '^[A-Za-z0-9]{4,12}$' then raise exception 'bad pin'; end if;
    insert into ed_accounts values(encode(gen_random_bytes(6),'hex'),trim(p_name),trim(coalesce(p_pos,'')),p_role,crypt(p_pin,gen_salt('bf',8)));
  else
    select * into old from ed_accounts where id=p_id; if not found then raise exception 'missing'; end if;
    if old.role='admin' and p_role<>'admin' and (select count(*) from ed_accounts where role='admin')<=1 then raise exception 'last admin'; end if;
    if coalesce(p_pin,'')<>'' and p_pin !~ '^[A-Za-z0-9]{4,12}$' then raise exception 'bad pin'; end if;
    update ed_accounts set name=trim(p_name),pos=trim(coalesce(p_pos,'')),role=p_role,
      pin_hash=case when coalesce(p_pin,'')<>'' then crypt(p_pin,gen_salt('bf',8)) else pin_hash end where id=p_id;
    if coalesce(p_pin,'')<>'' then delete from ed_sessions where account_id=p_id; end if;
  end if;
end $$;

create or replace function ed_acct_del(tok text, p_id text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts; old ed_accounts;
begin
  a:=ed_who(tok); if a.role is distinct from 'admin' then raise exception 'admin only'; end if;
  select * into old from ed_accounts where id=p_id; if not found then return; end if;
  if old.role='admin' and (select count(*) from ed_accounts where role='admin')<=1 then raise exception 'last admin'; end if;
  delete from ed_accounts where id=p_id;
end $$;

revoke all on function ed_who(text), ed_mk(text) from public, anon, authenticated;
grant execute on function ed_status(), ed_setup(text,text,text), ed_login(text,text), ed_logout(text),
  ed_pull(text,timestamptz), ed_push(text,jsonb,jsonb), ed_clear(text), ed_rule_set(text,jsonb),
  ed_acct_save(text,text,text,text,text,text), ed_acct_del(text,text) to anon, authenticated;
