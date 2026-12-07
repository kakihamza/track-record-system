-- Exam-submission intake: professors submit a prepared exam (filière, matière, type, PDF)
-- through a public link (app/exam-submit.html). Academic Affairs reviews and confirms them
-- through app/academic-review.html. Run this once in Supabase > SQL Editor, after
-- supabase-setup.sql has already been applied.

-- Outbound HTTP, used to send the professor a confirmation email on submit.
create extension if not exists pg_net with schema extensions;

-- Allow a new "academic" role alongside admin/staff/guest.
alter table ed_accounts drop constraint if exists ed_accounts_role_check;
alter table ed_accounts add constraint ed_accounts_role_check check (role in ('admin','staff','guest','academic'));

-- Secrets usable only inside security-definer functions (never exposed to anon/authenticated).
create table if not exists ed_secrets(key text primary key, value text);
alter table ed_secrets enable row level security;
revoke all on ed_secrets from anon, authenticated;

-- One row per submitted exam.
create table if not exists ed_exam_submissions(
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  professor_email text not null,
  filiere text not null,
  matiere text not null,
  type_formation text not null,
  type_examen text not null,
  file_path text not null,
  file_name text not null,
  status text not null default 'pending' check (status in ('pending','confirmed','rejected')),
  confirmed_by text,
  confirmed_at timestamptz);
create index if not exists ed_exam_submissions_status on ed_exam_submissions(status, created_at);

alter table ed_exam_submissions enable row level security;
revoke all on ed_exam_submissions from anon, authenticated;

-- Storage bucket for the uploaded PDFs. Each file lives at a random, unguessable path
-- (the professor's upload code picks it), and the bucket is not listable, so "public"
-- here only means "readable if you already have the exact path" — the same model as a
-- normal unlisted share link. Anonymous callers may INSERT (upload) a new file but not
-- overwrite or delete existing ones.
insert into storage.buckets (id, name, public)
  values ('exam-submissions','exam-submissions', true)
  on conflict (id) do update set public=true;

drop policy if exists "exam_submissions_anon_insert" on storage.objects;
create policy "exam_submissions_anon_insert" on storage.objects
  for insert to anon
  with check (bucket_id = 'exam-submissions');

-- Public, unauthenticated: a professor submits one exam. Best-effort confirmation
-- email (never blocks or fails the submission if no key is configured yet or the
-- send fails).
create or replace function ed_exam_submit(
  p_email text, p_filiere text, p_matiere text,
  p_type_formation text, p_type_examen text,
  p_file_path text, p_file_name text
) returns uuid
language plpgsql security definer set search_path = public, extensions as $$
declare v_id uuid; v_key text;
begin
  if coalesce(trim(p_email),'')='' or p_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'bad email'; end if;
  if coalesce(trim(p_filiere),'')='' or coalesce(trim(p_matiere),'')='' or coalesce(trim(p_file_path),'')='' then
    raise exception 'bad input';
  end if;

  insert into ed_exam_submissions(professor_email, filiere, matiere, type_formation, type_examen, file_path, file_name)
  values (trim(p_email), p_filiere, p_matiere, p_type_formation, p_type_examen, p_file_path, p_file_name)
  returning id into v_id;

  select value into v_key from ed_secrets where key='resend_api_key';
  if v_key is not null then
    begin
      perform net.http_post(
        url := 'https://api.resend.com/emails',
        headers := jsonb_build_object('Authorization','Bearer '||v_key,'Content-Type','application/json'),
        body := jsonb_build_object(
          'from','Academie Arabe Djibouti <onboarding@resend.dev>',
          'to', jsonb_build_array(trim(p_email)),
          'subject','Sujet d''examen bien reçu',
          'html', '<p>Bonjour,</p><p>Nous avons bien reçu votre sujet d''examen pour <b>'||p_matiere||'</b> ('||p_filiere||', '||coalesce(p_type_examen,'')||').</p><p>Il est en cours de vérification par les affaires académiques.</p><p>Merci,<br>Academie Arabe Djibouti</p>'
        )
      );
    exception when others then null; -- never fail the submission because of email
    end;
  end if;

  return v_id;
end $$;
grant execute on function ed_exam_submit(text,text,text,text,text,text,text) to anon;

-- Academic Affairs / admin: list submissions. Default is pending only, but Academic
-- Affairs can also browse the full archive (p_status null), search by professor email /
-- matiere / filiere, and page through it (p_limit/p_offset) -- records are kept
-- indefinitely, so this is the long-term archive view, not just a pending queue.
create or replace function ed_exam_list(tok text, p_status text default 'pending', p_search text default null, p_limit int default 100, p_offset int default 0) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin
  a := ed_who(tok); if a.id is null or a.role not in ('admin','academic') then raise exception 'auth'; end if;
  if p_limit is null or p_limit<1 or p_limit>500 then p_limit:=100; end if;
  if p_offset is null or p_offset<0 then p_offset:=0; end if;
  return jsonb_build_object(
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'id',s.id,'created_at',s.created_at,'professor_email',s.professor_email,'filiere',s.filiere,
        'matiere',s.matiere,'type_formation',s.type_formation,'type_examen',s.type_examen,
        'file_name',s.file_name,'file_path',s.file_path,'status',s.status,'confirmed_by',s.confirmed_by,'confirmed_at',s.confirmed_at
      ) order by s.created_at desc)
      from (
        select * from ed_exam_submissions
        where (p_status is null or status=p_status)
          and (p_search is null or p_search='' or professor_email ilike '%'||p_search||'%' or matiere ilike '%'||p_search||'%' or filiere ilike '%'||p_search||'%')
        order by created_at desc
        limit p_limit offset p_offset
      ) s
    ),'[]'::jsonb),
    'total', (select count(*) from ed_exam_submissions
        where (p_status is null or status=p_status)
          and (p_search is null or p_search='' or professor_email ilike '%'||p_search||'%' or matiere ilike '%'||p_search||'%' or filiere ilike '%'||p_search||'%'))
  );
end $$;

-- Academic Affairs / admin: confirm, reject, or undo (back to pending) a submission.
create or replace function ed_exam_review(tok text, p_id uuid, p_status text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin
  a := ed_who(tok); if a.id is null or a.role not in ('admin','academic') then raise exception 'auth'; end if;
  if p_status not in ('confirmed','rejected','pending') then raise exception 'bad status'; end if;
  if p_status='pending' then
    update ed_exam_submissions set status='pending', confirmed_by=null, confirmed_at=null where id=p_id;
  else
    update ed_exam_submissions set status=p_status, confirmed_by=a.name, confirmed_at=now() where id=p_id;
  end if;
end $$;

-- Lightweight "who am I" for a stored session token, usable by any role -- including
-- academic, which ed_pull now deliberately rejects. academic-review.html uses this to
-- restore a session on page reload instead of ed_pull.
create or replace function ed_whoami(tok text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin
  a := ed_who(tok); if a.id is null then raise exception 'auth'; end if;
  return jsonb_build_object('id',a.id,'name',a.name,'pos',a.pos,'role',a.role);
end $$;

-- Pre-login account list for the Academic Affairs sign-in dropdown (academic-review.html).
-- Mirrors what ed_status() does for the main TRS login page, but scoped to role='academic'
-- only, and callable with no token -- same reasoning as ed_status: it's just names/positions
-- for a picklist, never PINs, never the other roles' accounts.
create or replace function ed_academic_status() returns jsonb
language sql security definer set search_path = public, extensions as $$
  select jsonb_build_object('accounts',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'pos',pos) order by name)
    from ed_accounts where role='academic'),'[]'::jsonb))
$$;

-- Academic Affairs: list the other Academic Affairs accounts (name/position only, never PINs).
create or replace function ed_academic_accts(tok text) returns jsonb
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts;
begin
  a := ed_who(tok); if a.id is null or a.role<>'academic' then raise exception 'auth'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'pos',pos) order by name)
    from ed_accounts where role='academic'),'[]'::jsonb);
end $$;

-- Academic Affairs: add another Academic Affairs account, or reset one's name/PIN.
-- Deliberately scoped to role='academic' only -- an Academic Affairs account can never
-- create or touch an admin/staff/guest account this way.
create or replace function ed_academic_acct_save(tok text, p_id text, p_name text, p_pos text, p_pin text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts; old ed_accounts;
begin
  a := ed_who(tok); if a.id is null or a.role<>'academic' then raise exception 'auth'; end if;
  if coalesce(trim(p_name),'')='' then raise exception 'bad input'; end if;
  if coalesce(p_id,'')='' then
    if p_pin !~ '^[A-Za-z0-9]{4,12}$' then raise exception 'bad pin'; end if;
    insert into ed_accounts values(encode(gen_random_bytes(6),'hex'),trim(p_name),trim(coalesce(p_pos,'')),'academic',crypt(p_pin,gen_salt('bf',8)));
  else
    select * into old from ed_accounts where id=p_id and role='academic'; if not found then raise exception 'missing'; end if;
    if coalesce(p_pin,'')<>'' and p_pin !~ '^[A-Za-z0-9]{4,12}$' then raise exception 'bad pin'; end if;
    update ed_accounts set name=trim(p_name),pos=trim(coalesce(p_pos,'')),
      pin_hash=case when coalesce(p_pin,'')<>'' then crypt(p_pin,gen_salt('bf',8)) else pin_hash end where id=p_id;
    if coalesce(p_pin,'')<>'' then delete from ed_sessions where account_id=p_id; end if;
  end if;
end $$;

grant execute on function ed_exam_list(text,text,text,int,int), ed_exam_review(text,uuid,text),
  ed_whoami(text), ed_academic_status(), ed_academic_accts(text), ed_academic_acct_save(text,text,text,text,text) to anon, authenticated;

-- ed_acct_save (from supabase-setup.sql) hardcodes the roles it accepts, so it must be
-- redefined here too, or the admin dashboard's "Add an account" screen will reject the
-- new "academic" role even though the table and ed_login already allow it.
create or replace function ed_acct_save(tok text, p_id text, p_name text, p_pos text, p_role text, p_pin text) returns void
language plpgsql security definer set search_path = public, extensions as $$
declare a ed_accounts; old ed_accounts;
begin
  a:=ed_who(tok); if a.role is distinct from 'admin' then raise exception 'admin only'; end if;
  if coalesce(trim(p_name),'')='' or p_role not in ('admin','staff','guest','academic') then raise exception 'bad input'; end if;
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

-- One-time: set the Resend API key once you have one.
-- insert into ed_secrets(key,value) values ('resend_api_key','re_xxx') on conflict(key) do update set value=excluded.value;
