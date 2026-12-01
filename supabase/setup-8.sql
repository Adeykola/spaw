-- ============================================================================
-- Dr AjokeSings: Supabase setup, part 8 — volunteer certificates
-- Volunteers download their certificate of appreciation at /certificate by
-- typing the email they volunteered with. Each one gets a certificate number
-- the first time, kept from then on, so the ID on it (SPAW26-VOL-00001) is
-- the same every time they download it.
--
-- Run it once, after parts 1 to 7 (setup.sql to setup-7.sql):
--   Supabase → SQL Editor → New query → paste all of this → Run.
-- Running it again is safe.
--
-- Visitors still never read the volunteers table: volunteer_certificate()
-- hands back only the name and certificate ID for the email typed in.
-- ============================================================================


-- ----------------------------------------------------------------------------
-- 1. The certificates given out, numbered in the order of first download
--    Kept apart from volunteers so giving one out isn't a change to the
--    volunteer ("changed by", the activity log).
-- ----------------------------------------------------------------------------
create table if not exists public.volunteer_certificates (
  volunteer_id    text primary key references public.volunteers (id) on delete cascade,
  certificate_no  integer generated always as identity unique,
  issued_at       timestamptz not null default now()
);

alter table public.volunteer_certificates enable row level security;
revoke all on public.volunteer_certificates from anon;
grant select on public.volunteer_certificates to authenticated;
drop policy if exists "the team reads volunteer certificates" on public.volunteer_certificates;
create policy "the team reads volunteer certificates" on public.volunteer_certificates for select to authenticated using (public.is_admin());


-- ----------------------------------------------------------------------------
-- 2. A volunteer's certificate, by email
--    Anyone who volunteered and wasn't declined. Null when there's no one.
-- ----------------------------------------------------------------------------
create or replace function public.volunteer_certificate(p_email text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  mail  text := lower(trim(coalesce(p_email, '')));
  v     public.volunteers;
  num   integer;
begin
  if mail !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'That email address doesn''t look right.'; end if;
  select * into v from public.volunteers
   where lower(email) = mail and status <> 'declined'
   order by submitted_at limit 1;
  if not found then return null; end if;
  insert into public.volunteer_certificates (volunteer_id) values (v.id) on conflict (volunteer_id) do nothing;
  select certificate_no into num from public.volunteer_certificates where volunteer_id = v.id;
  return jsonb_build_object('name', v.full_name, 'certificateId', 'SPAW26-VOL-' || lpad(num::text, 5, '0'));
end $$;

grant execute on function public.volunteer_certificate(text) to anon, authenticated;
