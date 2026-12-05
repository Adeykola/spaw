-- ============================================================================
-- Dr AjokeSings: Supabase setup, part 9 — testimonies and reviews
-- What participants send after an event, from the links shared by email and
-- SMS: testimonies at /testimonies and reviews at /SPAW-Review. Each one
-- keeps whether we may share it (with their name, without it, or not at
-- all). The admin has a screen for each (Inbox → Testimonies, Reviews).
--
-- Run it once, after parts 1 to 8 (setup.sql to setup-8.sql):
--   Supabase → SQL Editor → New query → paste all of this → Run.
-- Running it again is safe.
--
-- Visitors never read any of this: they send it through submit_testimony()
-- and submit_review(), which check it first. The admin team reads and
-- updates it signed in, and only Owners can delete, as for the rest of the
-- inbox.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1. The tables
-- ----------------------------------------------------------------------------
create table if not exists public.testimonies (
  id             text primary key,
  full_name      text not null,
  email          text not null,
  phone          text,
  status         text not null default 'new' check (status in ('new', 'read', 'shared', 'archived')),
  data           jsonb not null default '{}',  -- the event, the testimony, and whether we may share it
  note           text,                         -- the team's private notes
  submitted_at   timestamptz not null default now(),
  updated_at     timestamptz,
  updated_by     text
);
create index if not exists testimonies_submitted on public.testimonies (submitted_at desc);
create index if not exists testimonies_email on public.testimonies (email);

create table if not exists public.reviews (
  id             text primary key,
  full_name      text not null,
  email          text not null,
  phone          text,
  rating         smallint not null check (rating between 1 and 5),
  status         text not null default 'new' check (status in ('new', 'read', 'shared', 'archived')),
  data           jsonb not null default '{}',  -- the event, the review, what to do better, would they recommend it, and whether we may share it
  note           text,
  submitted_at   timestamptz not null default now(),
  updated_at     timestamptz,
  updated_by     text
);
create index if not exists reviews_submitted on public.reviews (submitted_at desc);
create index if not exists reviews_email on public.reviews (email);

-- Who changed what and when, and status changes in the activity log, as
-- for the rest of the inbox (setup-2.sql).
do $$
declare t text;
begin
  foreach t in array array['testimonies', 'reviews'] loop
    execute format('drop trigger if exists %1$s_stamp on public.%1$s', t);
    execute format('create trigger %1$s_stamp before update on public.%1$s for each row execute function public.stamp_change()', t);
    execute format('drop trigger if exists %1$s_log on public.%1$s', t);
    execute format('create trigger %1$s_log after update on public.%1$s for each row execute function public.log_inbox_change()', t);
  end loop;
end $$;


-- ----------------------------------------------------------------------------
-- 2. The rules: the team reads and updates; Owners delete
-- ----------------------------------------------------------------------------
alter table public.testimonies enable row level security;
revoke all on public.testimonies from anon;   -- visitors only ever send, through submit_testimony()
grant select, update, delete on public.testimonies to authenticated;
drop policy if exists "the team reads testimonies" on public.testimonies;
create policy "the team reads testimonies" on public.testimonies for select to authenticated using (public.is_admin());
drop policy if exists "the team updates testimonies" on public.testimonies;
create policy "the team updates testimonies" on public.testimonies for update to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "owners delete testimonies" on public.testimonies;
create policy "owners delete testimonies" on public.testimonies for delete to authenticated using (public.is_admin(array['owner']));

alter table public.reviews enable row level security;
revoke all on public.reviews from anon;       -- visitors only ever send, through submit_review()
grant select, update, delete on public.reviews to authenticated;
drop policy if exists "the team reads reviews" on public.reviews;
create policy "the team reads reviews" on public.reviews for select to authenticated using (public.is_admin());
drop policy if exists "the team updates reviews" on public.reviews;
create policy "the team updates reviews" on public.reviews for update to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "owners delete reviews" on public.reviews;
create policy "owners delete reviews" on public.reviews for delete to authenticated using (public.is_admin(array['owner']));


-- ----------------------------------------------------------------------------
-- 3. Sending one. Someone may send more than one, but not more than five a
--    day from one email.
-- ----------------------------------------------------------------------------
create or replace function public.submit_testimony(payload jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  mail   text := lower(trim(coalesce(payload ->> 'email', '')));
  who    text := regexp_replace(trim(coalesce(payload ->> 'fullName', '')), '\s+', ' ', 'g');
  story  text := trim(coalesce(payload ->> 'testimony', ''));
  share  text := coalesce(payload ->> 'permission', '');
  ref    text;
begin
  if length(payload::text) > 20000 then raise exception 'That testimony is too long.'; end if;
  if length(who) = 0 or length(story) = 0 then raise exception 'Please complete all required fields before sending.'; end if;
  if mail !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'That email address doesn''t look right.'; end if;
  if share not in ('name', 'anonymous', 'private') then raise exception 'Tell us whether we may share your testimony.'; end if;
  if (select count(*) from public.testimonies t where t.email = mail and t.submitted_at > now() - interval '1 day') >= 5 then
    raise exception 'Thank you! We''ve had several testimonies from you today. Please send more tomorrow.';
  end if;

  ref := public.new_ref('TST');
  insert into public.testimonies (id, full_name, email, phone, data)
  values (
    ref, left(who, 200), mail, left(nullif(trim(coalesce(payload ->> 'phone', '')), ''), 40),
    jsonb_strip_nulls(jsonb_build_object(
      'event', left(nullif(trim(coalesce(payload ->> 'event', '')), ''), 200),
      'testimony', left(story, 8000),
      'permission', share
    ))
  );
  return jsonb_build_object('id', ref, 'email', mail, 'submittedAt', now());
end $$;

grant execute on function public.submit_testimony(jsonb) to anon, authenticated;


create or replace function public.submit_review(payload jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  mail   text := lower(trim(coalesce(payload ->> 'email', '')));
  who    text := regexp_replace(trim(coalesce(payload ->> 'fullName', '')), '\s+', ' ', 'g');
  said   text := trim(coalesce(payload ->> 'review', ''));
  stars  int;
  share  text := coalesce(payload ->> 'permission', '');
  ref    text;
begin
  if length(payload::text) > 20000 then raise exception 'That review is too long.'; end if;
  if length(who) = 0 or length(said) = 0 then raise exception 'Please complete all required fields before sending.'; end if;
  if mail !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'That email address doesn''t look right.'; end if;
  begin
    stars := (payload ->> 'rating')::int;
  exception when others then stars := null;
  end;
  if stars is null or stars not between 1 and 5 then raise exception 'Choose a rating from 1 to 5 stars.'; end if;
  if share not in ('name', 'anonymous', 'private') then raise exception 'Tell us whether we may share your review.'; end if;
  if (select count(*) from public.reviews r where r.email = mail and r.submitted_at > now() - interval '1 day') >= 5 then
    raise exception 'Thank you! We''ve had several reviews from you today. Please send more tomorrow.';
  end if;

  ref := public.new_ref('REV');
  insert into public.reviews (id, full_name, email, phone, rating, data)
  values (
    ref, left(who, 200), mail, left(nullif(trim(coalesce(payload ->> 'phone', '')), ''), 40), stars,
    jsonb_strip_nulls(jsonb_build_object(
      'event', left(nullif(trim(coalesce(payload ->> 'event', '')), ''), 200),
      'review', left(said, 8000),
      'improve', left(nullif(trim(coalesce(payload ->> 'improve', '')), ''), 4000),
      'recommend', left(nullif(trim(coalesce(payload ->> 'recommend', '')), ''), 20),
      'permission', share
    ))
  );
  return jsonb_build_object('id', ref, 'email', mail, 'submittedAt', now());
end $$;

grant execute on function public.submit_review(jsonb) to anon, authenticated;
