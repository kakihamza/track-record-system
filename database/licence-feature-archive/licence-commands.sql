-- Track Record system : licence commands. Run ONE block at a time in Supabase > SQL Editor.
-- Dates are YYYY-MM-DD. "paid_until" is the last day the school may use the app normally.
-- After that date the app keeps working during the grace days, then locks.

-- 1) START or CHANGE the subscription (edit the date, grace days and the message first)
insert into ed_license(id, paid_until, grace_days, msg)
values (1, '2027-01-05', 15, 'Please contact the developer on +253 XX XX XX XX to renew.')
on conflict (id) do update
  set paid_until=excluded.paid_until, grace_days=excluded.grace_days, msg=excluded.msg;

-- 2) The school paid: add one more month (works while the licence is still valid)
update ed_license set paid_until = (paid_until + interval '1 month')::date where id=1;

-- 2b) The school paid late (already expired): set the new date from today
update ed_license set paid_until = (current_date + interval '1 month')::date where id=1;

-- 3) LOCK NOW (no grace)
update ed_license set paid_until = current_date - 1000 where id=1;

-- 4) Remove the licence completely (the app never locks)
delete from ed_license;

-- 5) CHECK the state (s = ok / warn / grace / locked, d = days left, u = paid until)
select ed_lic();
