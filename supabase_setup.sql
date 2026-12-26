-- ============================================================================
-- Super Goal 2 (Grade 8 English Review) — Supabase Database Setup
-- Paste this entire file into Supabase Dashboard -> SQL Editor -> Run
-- Privacy: Row Level Security (RLS) allows visitors ONLY to submit (INSERT).
-- Emails, phone numbers, and student/teacher data CANNOT be read by visitors;
-- ONLY you can view/export them inside your Supabase Table Editor.
-- ============================================================================

-- 1. Optional Student & Teacher Registrations (all personal fields optional)
create table if not exists public.registrations (
  id uuid primary key default gen_random_uuid(),
  role text default 'طالب',
  full_name text,
  email text,
  phone text,
  newsletter_opt_in boolean default false,
  app_version text,
  created_at timestamptz not null default now()
);

alter table public.registrations enable row level security;

drop policy if exists "allow_public_insert_registrations" on public.registrations;
create policy "allow_public_insert_registrations"
  on public.registrations
  for insert
  to anon, authenticated
  with check (true);

-- Explicitly NO select/update/delete policies for anon:
-- Visitors can NEVER read other people's emails or phone numbers.

-- 2. Private Newsletter Subscribers (emails hidden from everyone except owner)
create table if not exists public.newsletter_subscribers (
  id uuid primary key default gen_random_uuid(),
  email text not null,
  source text default 'footer',
  app_version text,
  created_at timestamptz not null default now()
);

create unique index if not exists newsletter_subscribers_email_lower_idx
  on public.newsletter_subscribers (lower(email));

alter table public.newsletter_subscribers enable row level security;

drop policy if exists "allow_public_insert_newsletter" on public.newsletter_subscribers;
create policy "allow_public_insert_newsletter"
  on public.newsletter_subscribers
  for insert
  to anon, authenticated
  with check (char_length(trim(email)) >= 5 and position('@' in email) > 1);

-- 3. Ratings (1-5) & Written Feedback
create table if not exists public.feedback_entries (
  id uuid primary key default gen_random_uuid(),
  entry_kind text not null default 'feedback', -- 'feedback' or 'rating'
  category text,
  unit_label text,
  stars smallint check (stars is null or (stars >= 1 and stars <= 5)),
  message text,
  has_voice_note boolean default false,
  app_version text,
  created_at timestamptz not null default now()
);

alter table public.feedback_entries enable row level security;

drop policy if exists "allow_public_insert_feedback" on public.feedback_entries;
create policy "allow_public_insert_feedback"
  on public.feedback_entries
  for insert
  to anon, authenticated
  with check (true);

-- 4. Visit Counter Table (atomic counter, read/write only via safe RPCs)
create table if not exists public.site_stats (
  stat_key text primary key,
  stat_value bigint not null default 0,
  updated_at timestamptz not null default now()
);

insert into public.site_stats (stat_key, stat_value)
values ('visits', 0)
on conflict (stat_key) do nothing;

alter table public.site_stats enable row level security;

-- 5. Safe RPC: Increment visit counter by 1 and return new count
create or replace function public.increment_visit()
returns bigint
language plpgsql
security definer
set search_path = public
as $$
declare
  new_total bigint;
begin
  insert into public.site_stats (stat_key, stat_value, updated_at)
  values ('visits', 1, now())
  on conflict (stat_key)
  do update set
    stat_value = public.site_stats.stat_value + 1,
    updated_at = now()
  returning stat_value into new_total;

  return new_total;
end;
$$;

grant execute on function public.increment_visit() to anon, authenticated;

-- 6. Safe RPC: Return ONLY aggregate counts (ZERO emails or personal data!)
create or replace function public.get_owner_counts()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_visits bigint;
  v_regs bigint;
  v_news bigint;
  v_ratings bigint;
begin
  select coalesce(stat_value, 0) into v_visits
    from public.site_stats where stat_key = 'visits';
  select count(*) into v_regs from public.registrations;
  select count(*) into v_news from public.newsletter_subscribers;
  select count(*) into v_ratings from public.feedback_entries where entry_kind = 'rating';

  return jsonb_build_object(
    'visits', coalesce(v_visits, 0),
    'registrations', coalesce(v_regs, 0),
    'newsletter', coalesce(v_news, 0),
    'ratings', coalesce(v_ratings, 0)
  );
end;
$$;

grant execute on function public.get_owner_counts() to anon, authenticated;
