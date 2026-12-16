-- AquaVanguard source-centric Supabase migration
-- SAFE EXECUTION: rerunnable; no table drops, truncation, or row deletes.
-- Replaces the old global report idempotency constraint without changing report rows.
-- Execute once in the Supabase SQL Editor after reviewing the project and auth setup.
-- The migration creates tables, functions, triggers, indexes, and RLS policies.
-- It does not assign a real administrator because no verified account ID is known.

create extension if not exists pgcrypto;

revoke create on schema public from public, anon, authenticated;

create table if not exists public.user_profiles (
    id uuid primary key references auth.users (id) on delete cascade,
    display_name text check (
        display_name is null
        or (
            char_length(btrim (display_name)) between 1 and 80
            and display_name ! ~ '[[:cntrl:]]'
        )
    ),
    role text not null default 'community_member' check (
        role in (
            'community_member',
            'moderator',
            'professional_verifier',
            'organisation_administrator',
            'administrator'
        )
    ),
    onboarding_status text not null default 'pending' check (
        onboarding_status in (
            'pending',
            'approved',
            'suspended'
        )
    ),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create sequence if not exists public.water_source_id_seq start 1;

create sequence if not exists public.report_public_id_seq start 1;

create table if not exists public.submission_rate_limits (
    user_id uuid references auth.users (id) on delete cascade,
    action_type text not null,
    window_started_at timestamptz not null,
    submissions integer not null default 0 check (submissions >= 0),
    primary key (user_id, action_type)
);

alter table public.submission_rate_limits
add column if not exists user_id uuid,
add column if not exists action_type text,
add column if not exists window_started_at timestamptz default now(),
add column if not exists submissions integer default 0;

update public.submission_rate_limits
set
    window_started_at = coalesce(window_started_at, now()),
    submissions = greatest(coalesce(submissions, 0), 0)
where
    window_started_at is null
    or submissions is null
    or submissions < 0;

alter table public.submission_rate_limits
alter column window_started_at
set default now(),
alter column window_started_at
set
    not null,
alter column submissions
set default 0,
alter column submissions
set
    not null;

create table if not exists public.water_sources (
  id uuid primary key default gen_random_uuid(),
  public_id text not null unique
    default ('WS-' || lpad(nextval('public.water_source_id_seq')::text, 5, '0')),
  name text not null,
  source_type text not null
    check (source_type in ('River','Stream','Well','Borehole','Tap','Pond','Lake','Other')),
  state text not null,
  lga text,
  community text not null,
  approximate_lat numeric(8,5)
    check (approximate_lat is null or approximate_lat between -90 and 90),
  approximate_lng numeric(8,5)
    check (approximate_lng is null or approximate_lng between -180 and 180),
  preliminary_risk text not null default 'Low'
    check (preliminary_risk in ('Low','Medium','High')),
  risk_reasons text[] not null default '{}',
  verification_status text not null default 'not_verified'
    check (verification_status in (
      'not_verified','verification_requested','verification_pending_review',
      'professionally_verified','verification_rejected','retesting_recommended','outdated'
    )),
  activity_status text not null default 'active'
    check (activity_status in ('active','under_review','archived')),
  moderation_status text not null default 'pending'
    check (moderation_status in ('pending','approved','rejected')),
  registered_by uuid references auth.users(id) on delete set null,
  is_demonstration boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  public_id text not null unique
    default ('AV-' || lpad(nextval('public.report_public_id_seq')::text, 5, '0')),
  idempotency_key text,
  water_source_id uuid not null references public.water_sources(id) on delete restrict,
  reporter_id uuid references auth.users(id) on delete set null,
  title text not null,
  observations text not null,
  preliminary_risk text not null
    check (preliminary_risk in ('Low','Medium','High')),
  risk_reasons text[] not null default '{}',
  status text not null default 'submitted'
    check (status in (
      'submitted','received','awaiting_review','under_review','referred',
      'action_reported','follow_up_recorded','verification_pending',
      'independently_reviewed','closed','archived'
    )),
  visibility text not null default 'under_moderation'
    check (visibility in ('public','private','under_moderation')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.community_observations (
    id uuid primary key default gen_random_uuid (),
    water_source_id uuid not null references public.water_sources (id) on delete restrict,
    report_id uuid references public.reports (id) on delete set null,
    submitted_by uuid references auth.users (id) on delete set null,
    observations text not null,
    observation_type text not null,
    evidence_path text,
    moderation_status text not null default 'pending' check (
        moderation_status in (
            'pending',
            'approved',
            'rejected'
        )
    ),
    created_at timestamptz not null default now()
);

create table if not exists public.follow_ups (
    id uuid primary key default gen_random_uuid (),
    water_source_id uuid not null references public.water_sources (id) on delete restrict,
    report_id uuid references public.reports (id) on delete set null,
    submitted_by uuid references auth.users (id) on delete set null,
    parameter text,
    measurement_value text,
    units text,
    testing_method text,
    evidence_path text,
    moderation_status text not null default 'pending' check (
        moderation_status in (
            'pending',
            'approved',
            'rejected'
        )
    ),
    recorded_at timestamptz not null default now()
);

create table if not exists public.organizations (
    id uuid primary key default gen_random_uuid (),
    name text not null,
    jurisdiction text,
    approved boolean not null default false,
    created_at timestamptz not null default now()
);

create table if not exists public.verifier_credentials (
    id uuid primary key default gen_random_uuid (),
    user_id uuid not null references auth.users (id) on delete cascade,
    organization_id uuid references public.organizations (id),
    verifier_name text not null,
    professional_role text,
    credentials text,
    document_path text,
    approval_status text not null default 'pending' check (
        approval_status in (
            'pending',
            'approved',
            'rejected'
        )
    ),
    approved_by uuid references auth.users (id),
    approved_at timestamptz,
    created_at timestamptz not null default now()
);

create table if not exists public.verification_records (
    id uuid primary key default gen_random_uuid (),
    water_source_id uuid not null references public.water_sources (id) on delete restrict,
    verifier_credential_id uuid not null references public.verifier_credentials (id),
    reviewer_id uuid not null references auth.users (id),
    approved_by uuid references auth.users (id),
    verification_method text,
    sample_collected_at timestamptz,
    assessment_date timestamptz,
    laboratory_name text,
    limitations text,
    review_status text not null default 'pending_review' check (
        review_status in (
            'pending_review',
            'approved',
            'rejected',
            'retesting_recommended',
            'outdated'
        )
    ),
    verification_decision text,
    supporting_document_path text,
    created_at timestamptz not null default now()
);

create table if not exists public.verification_parameters (
    id uuid primary key default gen_random_uuid (),
    verification_record_id uuid not null references public.verification_records (id) on delete cascade,
    parameter text not null,
    result_value text,
    units text,
    reference_standard text,
    exceeds_reference boolean,
    created_at timestamptz not null default now()
);

create table if not exists public.source_timeline_events (
    id uuid primary key default gen_random_uuid (),
    water_source_id uuid not null references public.water_sources (id) on delete cascade,
    report_id uuid references public.reports (id) on delete set null,
    event_type text not null,
    description text not null,
    actor_id uuid references auth.users (id),
    owner_id uuid references auth.users (id) on delete set null,
    organization_id uuid references public.organizations (id),
    is_public boolean not null default false,
    occurred_at timestamptz not null default now()
);

create table if not exists public.report_status_history (
    id uuid primary key default gen_random_uuid (),
    report_id uuid not null references public.reports (id) on delete cascade,
    actor_id uuid references auth.users (id),
    previous_status text,
    new_status text not null,
    explanation text,
    is_public boolean not null default false,
    created_at timestamptz not null default now()
);

create table if not exists public.moderation_records (
    id uuid primary key default gen_random_uuid (),
    water_source_id uuid references public.water_sources (id) on delete cascade,
    report_id uuid references public.reports (id) on delete cascade,
    moderator_id uuid references auth.users (id),
    action text not null check (
        action in (
            'approved',
            'rejected',
            'requested_changes',
            'merged',
            'archived'
        )
    ),
    reason text,
    created_at timestamptz not null default now()
);

-- Keep applicant-facing reasons separate from staff-only moderation records.
-- Legacy observation/follow-up moderation rows lack target IDs and are not safely backfilled.
create table if not exists public.submission_review_outcomes (
    id uuid primary key default gen_random_uuid (),
    target_type text not null check (
        target_type in (
            'report',
            'water_source',
            'community_observation',
            'follow_up',
            'verifier_credential'
        )
    ),
    target_id uuid not null,
    owner_id uuid references auth.users (id) on delete set null,
    water_source_id uuid references public.water_sources (id) on delete set null,
    report_id uuid references public.reports (id) on delete set null,
    reviewer_id uuid references auth.users (id) on delete set null,
    outcome text not null check (outcome = 'rejected'),
    applicant_reason text not null check (
        char_length(btrim (applicant_reason)) between 1 and 1000
    ),
    created_at timestamptz not null default now()
);

create table if not exists public.report_subscriptions (
    water_source_id uuid not null references public.water_sources (id) on delete cascade,
    user_id uuid not null references auth.users (id) on delete cascade,
    notifications_enabled boolean not null default true,
    created_at timestamptz not null default now(),
    primary key (water_source_id, user_id)
);

create table if not exists public.notifications (
    id uuid primary key default gen_random_uuid (),
    user_id uuid not null references auth.users (id) on delete cascade,
    water_source_id uuid references public.water_sources (id) on delete cascade,
    report_id uuid references public.reports (id) on delete cascade,
    event_type text not null default 'system',
    event_key text,
    title text not null,
    body text not null,
    read_at timestamptz,
    created_at timestamptz not null default now()
);

-- Additive compatibility for installations created from earlier iterations of
-- this migration. Existing rows are retained; legacy reports without a source
-- remain private/unlisted until manually associated with the correct source.
alter table public.user_profiles
add column if not exists display_name text,
add column if not exists role text not null default 'community_member',
add column if not exists onboarding_status text not null default 'pending',
add column if not exists created_at timestamptz not null default now(),
add column if not exists updated_at timestamptz not null default now();

alter table public.water_sources
  add column if not exists id uuid default gen_random_uuid(),
  add column if not exists public_id text,
  add column if not exists name text,
  add column if not exists source_type text,
  add column if not exists state text,
  add column if not exists lga text,
  add column if not exists community text,
  add column if not exists approximate_lat numeric(8,5),
  add column if not exists approximate_lng numeric(8,5),
  add column if not exists preliminary_risk text not null default 'Low',
  add column if not exists risk_reasons text[] not null default '{}',
  add column if not exists verification_status text not null default 'not_verified',
  add column if not exists activity_status text not null default 'active',
  add column if not exists moderation_status text not null default 'pending',
  add column if not exists registered_by uuid,
  add column if not exists is_demonstration boolean not null default false,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now();

alter table public.reports
  add column if not exists id uuid default gen_random_uuid(),
  add column if not exists public_id text,
  add column if not exists idempotency_key text,
  add column if not exists water_source_id uuid,
  add column if not exists reporter_id uuid,
  add column if not exists title text,
  add column if not exists observations text,
  add column if not exists preliminary_risk text,
  add column if not exists risk_reasons text[] not null default '{}',
  add column if not exists status text not null default 'submitted',
  add column if not exists visibility text not null default 'under_moderation',
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now();

alter table public.community_observations
add column if not exists id uuid default gen_random_uuid (),
add column if not exists water_source_id uuid,
add column if not exists report_id uuid,
add column if not exists submitted_by uuid,
add column if not exists observations text,
add column if not exists observation_type text,
add column if not exists evidence_path text,
add column if not exists moderation_status text not null default 'pending',
add column if not exists created_at timestamptz not null default now();

alter table public.follow_ups
add column if not exists id uuid default gen_random_uuid (),
add column if not exists water_source_id uuid,
add column if not exists report_id uuid,
add column if not exists submitted_by uuid,
add column if not exists parameter text,
add column if not exists measurement_value text,
add column if not exists units text,
add column if not exists testing_method text,
add column if not exists evidence_path text,
add column if not exists moderation_status text not null default 'pending',
add column if not exists recorded_at timestamptz not null default now();

alter table public.organizations
add column if not exists id uuid default gen_random_uuid (),
add column if not exists name text,
add column if not exists jurisdiction text,
add column if not exists approved boolean not null default false,
add column if not exists created_at timestamptz not null default now();

alter table public.verifier_credentials
add column if not exists id uuid default gen_random_uuid (),
add column if not exists user_id uuid,
add column if not exists organization_id uuid,
add column if not exists verifier_name text,
add column if not exists professional_role text,
add column if not exists credentials text,
add column if not exists document_path text,
add column if not exists approval_status text not null default 'pending',
add column if not exists approved_by uuid,
add column if not exists approved_at timestamptz,
add column if not exists created_at timestamptz not null default now();

alter table public.verification_records
add column if not exists id uuid default gen_random_uuid (),
add column if not exists water_source_id uuid,
add column if not exists verifier_credential_id uuid,
add column if not exists reviewer_id uuid,
add column if not exists approved_by uuid,
add column if not exists verification_method text,
add column if not exists sample_collected_at timestamptz,
add column if not exists assessment_date timestamptz,
add column if not exists laboratory_name text,
add column if not exists limitations text,
add column if not exists review_status text not null default 'pending_review',
add column if not exists verification_decision text,
add column if not exists supporting_document_path text,
add column if not exists created_at timestamptz not null default now();

alter table public.verification_parameters
add column if not exists id uuid default gen_random_uuid (),
add column if not exists verification_record_id uuid,
add column if not exists parameter text,
add column if not exists result_value text,
add column if not exists units text,
add column if not exists reference_standard text,
add column if not exists exceeds_reference boolean,
add column if not exists created_at timestamptz not null default now();

alter table public.source_timeline_events
add column if not exists id uuid default gen_random_uuid (),
add column if not exists water_source_id uuid,
add column if not exists report_id uuid,
add column if not exists event_type text,
add column if not exists description text,
add column if not exists actor_id uuid,
add column if not exists owner_id uuid references auth.users (id) on delete set null,
add column if not exists organization_id uuid,
add column if not exists is_public boolean not null default false,
add column if not exists occurred_at timestamptz not null default now();

alter table public.report_status_history
add column if not exists id uuid default gen_random_uuid (),
add column if not exists report_id uuid,
add column if not exists actor_id uuid,
add column if not exists previous_status text,
add column if not exists new_status text,
add column if not exists explanation text,
add column if not exists is_public boolean not null default false,
add column if not exists created_at timestamptz not null default now();

alter table public.moderation_records
add column if not exists id uuid default gen_random_uuid (),
add column if not exists water_source_id uuid,
add column if not exists report_id uuid,
add column if not exists moderator_id uuid,
add column if not exists action text,
add column if not exists reason text,
add column if not exists created_at timestamptz not null default now();

alter table public.report_subscriptions
add column if not exists water_source_id uuid,
add column if not exists user_id uuid,
add column if not exists notifications_enabled boolean not null default true,
add column if not exists created_at timestamptz not null default now();

alter table public.notifications
add column if not exists id uuid default gen_random_uuid (),
add column if not exists user_id uuid,
add column if not exists water_source_id uuid,
add column if not exists report_id uuid,
add column if not exists event_type text not null default 'system',
add column if not exists event_key text,
add column if not exists title text,
add column if not exists body text,
add column if not exists read_at timestamptz,
add column if not exists created_at timestamptz not null default now();

alter table public.water_sources
  alter column id set default gen_random_uuid(),
  alter column public_id set default
    ('WS-' || lpad(nextval('public.water_source_id_seq')::text, 5, '0'));

alter table public.reports
  alter column id set default gen_random_uuid(),
  alter column public_id set default
    ('AV-' || lpad(nextval('public.report_public_id_seq')::text, 5, '0'));

alter table public.community_observations
alter column id
set default gen_random_uuid ();

alter table public.follow_ups
alter column id
set default gen_random_uuid ();

alter table public.organizations
alter column id
set default gen_random_uuid ();

alter table public.verifier_credentials
alter column id
set default gen_random_uuid ();

alter table public.verification_records
alter column id
set default gen_random_uuid ();

alter table public.verification_parameters
alter column id
set default gen_random_uuid ();

alter table public.source_timeline_events
alter column id
set default gen_random_uuid ();

alter table public.report_status_history
alter column id
set default gen_random_uuid ();

alter table public.moderation_records
alter column id
set default gen_random_uuid ();

alter table public.notifications
alter column id
set default gen_random_uuid ();

do $$
begin
  if exists (
    select 1 from pg_attribute
    where attrelid = 'public.reports'::regclass
      and attname = 'is_anonymous'
      and not attisdropped
  ) then
    alter table public.reports alter column is_anonymous set default false;
  end if;
  if exists (
    select 1 from pg_attribute
    where attrelid = 'public.community_observations'::regclass
      and attname = 'is_anonymous'
      and not attisdropped
  ) then
    alter table public.community_observations alter column is_anonymous set default false;
  end if;
  if exists (
    select 1 from pg_attribute
    where attrelid = 'public.follow_ups'::regclass
      and attname = 'is_anonymous'
      and not attisdropped
  ) then
    alter table public.follow_ups alter column is_anonymous set default false;
  end if;
end;
$$;

do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.user_profiles'::regclass
      and conname = 'av_profile_display_name_check'
  ) then
    alter table public.user_profiles
      add constraint av_profile_display_name_check
      check (
        display_name is null
        or (
          char_length(btrim(display_name)) between 1 and 80
          and display_name !~ '[[:cntrl:]]'
        )
      ) not valid;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.user_profiles'::regclass
      and conname = 'av_profile_role_check'
  ) then
    alter table public.user_profiles
      add constraint av_profile_role_check
      check (role in (
        'community_member','moderator','professional_verifier',
        'organisation_administrator','administrator'
      )) not valid;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.user_profiles'::regclass
      and conname = 'av_profile_onboarding_check'
  ) then
    alter table public.user_profiles
      add constraint av_profile_onboarding_check
      check (onboarding_status in ('pending','approved','suspended')) not valid;
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.submission_rate_limits'::regclass
      and conname = 'av_rate_submissions_nonnegative_check'
  ) then
    alter table public.submission_rate_limits
      add constraint av_rate_submissions_nonnegative_check
      check (submissions >= 0) not valid;
  end if;
end;
$$;

do $$
declare
  max_source_number bigint;
  max_report_number bigint;
  source_sequence_last bigint;
  report_sequence_last bigint;
  source_sequence_called boolean;
  report_sequence_called boolean;
  old_constraint record;
  old_index record;
  reporter_duplicates boolean;
begin
  update public.water_sources set id = gen_random_uuid() where id is null;
  update public.reports set id = gen_random_uuid() where id is null;
  update public.community_observations set id = gen_random_uuid() where id is null;
  update public.follow_ups set id = gen_random_uuid() where id is null;
  update public.organizations set id = gen_random_uuid() where id is null;
  update public.verifier_credentials set id = gen_random_uuid() where id is null;
  update public.verification_records set id = gen_random_uuid() where id is null;
  update public.verification_parameters set id = gen_random_uuid() where id is null;
  update public.source_timeline_events set id = gen_random_uuid() where id is null;
  update public.report_status_history set id = gen_random_uuid() where id is null;
  update public.moderation_records set id = gen_random_uuid() where id is null;
  update public.notifications set id = gen_random_uuid() where id is null;

  select coalesce(max(substring(public_id from '^WS-([0-9]+)$')::bigint), 0)
  into max_source_number
  from public.water_sources;
  select last_value, is_called
  into source_sequence_last, source_sequence_called
  from public.water_source_id_seq;
  if max_source_number > source_sequence_last then
    perform setval('public.water_source_id_seq', max_source_number, true);
  elsif max_source_number > 0 and not source_sequence_called then
    perform setval('public.water_source_id_seq', max_source_number, true);
  end if;
  update public.water_sources
  set public_id = 'WS-' || lpad(nextval('public.water_source_id_seq')::text, 5, '0')
  where public_id is null or btrim(public_id) = '';

  select coalesce(max(substring(public_id from '^AV-([0-9]+)$')::bigint), 0)
  into max_report_number
  from public.reports;
  select last_value, is_called
  into report_sequence_last, report_sequence_called
  from public.report_public_id_seq;
  if max_report_number > report_sequence_last then
    perform setval('public.report_public_id_seq', max_report_number, true);
  elsif max_report_number > 0 and not report_sequence_called then
    perform setval('public.report_public_id_seq', max_report_number, true);
  end if;
  update public.reports
  set public_id = 'AV-' || lpad(nextval('public.report_public_id_seq')::text, 5, '0')
  where public_id is null or btrim(public_id) = '';

  alter table public.water_sources
    alter column id set not null,
    alter column public_id set not null;
  alter table public.reports
    alter column id set not null,
    alter column public_id set not null;
  alter table public.community_observations alter column id set not null;
  alter table public.follow_ups alter column id set not null;
  alter table public.organizations alter column id set not null;
  alter table public.verifier_credentials alter column id set not null;
  alter table public.verification_records alter column id set not null;
  alter table public.verification_parameters alter column id set not null;
  alter table public.source_timeline_events alter column id set not null;
  alter table public.report_status_history alter column id set not null;
  alter table public.moderation_records alter column id set not null;
  alter table public.notifications alter column id set not null;

  select exists (
    select 1
    from public.reports
    where reporter_id is not null
      and idempotency_key is not null
    group by reporter_id, idempotency_key
    having count(*) > 1
  ) into reporter_duplicates;
  if reporter_duplicates then
    raise exception 'Duplicate report idempotency keys exist for a reporter; resolve these rows before applying the migration';
  end if;

  for old_constraint in
    select c.conname
    from pg_constraint c
    join pg_attribute a
      on a.attrelid = c.conrelid
     and a.attnum = any(c.conkey)
    where c.conrelid = 'public.reports'::regclass
      and c.contype = 'u'
      and a.attname = 'idempotency_key'
      and cardinality(c.conkey) = 1
  loop
    execute format(
      'alter table public.reports drop constraint %I',
      old_constraint.conname
    );
  end loop;

  for old_index in
    select idx.relname
    from pg_index i
    join pg_class idx on idx.oid = i.indexrelid
    join pg_attribute a
      on a.attrelid = i.indrelid
     and a.attnum = i.indkey[0]
    where i.indrelid = 'public.reports'::regclass
      and i.indisunique
      and i.indnkeyatts = 1
      and a.attname = 'idempotency_key'
      and not exists (
        select 1 from pg_constraint c where c.conindid = i.indexrelid
      )
  loop
    execute format('drop index public.%I', old_index.relname);
  end loop;
end;
$$;

create or replace function public.community_source_accepts_submissions(p_source_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1
    from public.water_sources
    where id = p_source_id
      and moderation_status in ('pending','approved')
      and activity_status = 'active'
      and is_demonstration = false
  );
$$;

do $$
declare
  index_spec record;
begin
  for index_spec in
    select *
    from (values
      ('water_sources', 'id', 'water_sources_id_compat_uidx'),
      ('user_profiles', 'id', 'user_profiles_id_compat_uidx'),
      ('water_sources', 'public_id', 'water_sources_public_id_compat_uidx'),
      ('reports', 'id', 'reports_id_compat_uidx'),
      ('reports', 'public_id', 'reports_public_id_compat_uidx'),
      ('organizations', 'id', 'organizations_id_compat_uidx'),
      ('verifier_credentials', 'id', 'verifier_credentials_id_compat_uidx'),
      ('verification_records', 'id', 'verification_records_id_compat_uidx'),
      ('verification_parameters', 'id', 'verification_parameters_id_compat_uidx'),
      ('community_observations', 'id', 'observations_id_compat_uidx'),
      ('follow_ups', 'id', 'follow_ups_id_compat_uidx'),
      ('source_timeline_events', 'id', 'timeline_events_id_compat_uidx'),
      ('report_status_history', 'id', 'report_status_history_id_compat_uidx'),
      ('moderation_records', 'id', 'moderation_records_id_compat_uidx'),
      ('notifications', 'id', 'notifications_id_compat_uidx')
    ) as required_indexes(table_name, column_name, index_name)
  loop
    if not exists (
      select 1
      from pg_index i
      join pg_attribute a
        on a.attrelid = i.indrelid
       and a.attnum = i.indkey[0]
      where i.indrelid = format('public.%I', index_spec.table_name)::regclass
        and i.indisunique
        and i.indnkeyatts = 1
        and a.attname = index_spec.column_name
    ) then
      execute format(
        'create unique index %I on public.%I (%I)',
        index_spec.index_name,
        index_spec.table_name,
        index_spec.column_name
      );
    end if;
  end loop;
end;
$$;

do $$
begin
  if exists (
    select 1 from public.submission_rate_limits
    where user_id is not null
    group by user_id, action_type
    having count(*) > 1
  ) then
    raise exception 'Duplicate submission quota rows exist per user/action; resolve them before applying the unique index';
  end if;
end;
$$;

create unique index if not exists submission_rate_limits_user_action_uidx on public.submission_rate_limits (user_id, action_type);

do $$
declare
  fk_spec record;
begin
  for fk_spec in
    select *
    from (values
      ('user_profiles', 'id', 'auth', 'users', 'cascade'),
      ('water_sources', 'registered_by', 'auth', 'users', 'set null'),
      ('reports', 'water_source_id', 'public', 'water_sources', 'restrict'),
      ('reports', 'reporter_id', 'auth', 'users', 'set null'),
      ('community_observations', 'water_source_id', 'public', 'water_sources', 'restrict'),
      ('community_observations', 'report_id', 'public', 'reports', 'set null'),
      ('community_observations', 'submitted_by', 'auth', 'users', 'set null'),
      ('follow_ups', 'water_source_id', 'public', 'water_sources', 'restrict'),
      ('follow_ups', 'report_id', 'public', 'reports', 'set null'),
      ('follow_ups', 'submitted_by', 'auth', 'users', 'set null'),
      ('verifier_credentials', 'user_id', 'auth', 'users', 'cascade'),
      ('verifier_credentials', 'organization_id', 'public', 'organizations', 'no action'),
      ('verifier_credentials', 'approved_by', 'auth', 'users', 'no action'),
      ('verification_records', 'water_source_id', 'public', 'water_sources', 'restrict'),
      ('verification_records', 'verifier_credential_id', 'public', 'verifier_credentials', 'no action'),
      ('verification_records', 'reviewer_id', 'auth', 'users', 'no action'),
      ('verification_records', 'approved_by', 'auth', 'users', 'no action'),
      ('verification_parameters', 'verification_record_id', 'public', 'verification_records', 'cascade'),
      ('source_timeline_events', 'water_source_id', 'public', 'water_sources', 'cascade'),
      ('source_timeline_events', 'report_id', 'public', 'reports', 'set null'),
      ('source_timeline_events', 'actor_id', 'auth', 'users', 'no action'),
      ('source_timeline_events', 'organization_id', 'public', 'organizations', 'no action'),
      ('report_status_history', 'report_id', 'public', 'reports', 'cascade'),
      ('report_status_history', 'actor_id', 'auth', 'users', 'no action'),
      ('moderation_records', 'water_source_id', 'public', 'water_sources', 'cascade'),
      ('moderation_records', 'report_id', 'public', 'reports', 'cascade'),
      ('moderation_records', 'moderator_id', 'auth', 'users', 'no action'),
      ('report_subscriptions', 'water_source_id', 'public', 'water_sources', 'cascade'),
      ('report_subscriptions', 'user_id', 'auth', 'users', 'cascade'),
      ('notifications', 'user_id', 'auth', 'users', 'cascade'),
      ('notifications', 'water_source_id', 'public', 'water_sources', 'cascade'),
      ('notifications', 'report_id', 'public', 'reports', 'cascade'),
      ('submission_rate_limits', 'user_id', 'auth', 'users', 'cascade')
    ) as required_fks(table_name, column_name, ref_schema, ref_table, delete_action)
  loop
    if not exists (
      select 1
      from pg_constraint c
      where c.conrelid = format('public.%I', fk_spec.table_name)::regclass
        and c.conname = fk_spec.table_name || '_' || fk_spec.column_name || '_fkey'
    ) then
      execute format(
        'alter table public.%I add constraint %I foreign key (%I) references %I.%I(id) on delete %s not valid',
        fk_spec.table_name,
        fk_spec.table_name || '_' || fk_spec.column_name || '_fkey',
        fk_spec.column_name,
        fk_spec.ref_schema,
        fk_spec.ref_table,
        fk_spec.delete_action
      );
    end if;
  end loop;
end;
$$;

create index if not exists sources_discovery_idx
  on public.water_sources (moderation_status, preliminary_risk, verification_status, state, community, updated_at desc);
create index if not exists sources_location_idx
  on public.water_sources (state, lga, community);
create index if not exists reports_source_idx on public.reports (water_source_id, created_at desc);
create index if not exists reports_public_idx on public.reports (public_id);
do $$
begin
  if exists (
    select 1 from public.report_subscriptions
    group by water_source_id, user_id
    having count(*) > 1
  ) then
    raise exception 'Duplicate source subscriptions exist; resolve them before applying the unique index';
  end if;
  if exists (
    select 1 from public.notifications
    where event_key is not null
    group by user_id, event_key
    having count(*) > 1
  ) then
    raise exception 'Duplicate notification event keys exist per user; resolve them before applying the unique index';
  end if;
end;
$$;
create unique index if not exists notifications_user_event_key_uidx
  on public.notifications (user_id, event_key)
  where event_key is not null;
create unique index if not exists report_subscriptions_source_user_uidx
  on public.report_subscriptions (water_source_id, user_id);
-- Replace the former global key with reporter-scoped idempotency without changing report rows.
create unique index if not exists reports_reporter_idempotency_key_uidx
  on public.reports (reporter_id, idempotency_key)
  where idempotency_key is not null;
create index if not exists observations_source_idx
  on public.community_observations (water_source_id, moderation_status, created_at desc);
create index if not exists followups_source_idx
  on public.follow_ups (water_source_id, moderation_status, recorded_at desc);
create index if not exists verification_source_idx
  on public.verification_records (water_source_id, review_status, created_at desc);
create index if not exists timeline_source_idx
  on public.source_timeline_events (water_source_id, is_public, occurred_at desc);
create index if not exists timeline_owner_idx
  on public.source_timeline_events (owner_id, occurred_at desc)
  where owner_id is not null;
create index if not exists submission_review_outcomes_owner_idx
  on public.submission_review_outcomes (owner_id, created_at desc)
  where owner_id is not null;

create or replace function public.is_administrator()
returns boolean language sql stable security definer set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.user_profiles
    where id = auth.uid()
      and role = 'administrator'
      and onboarding_status = 'approved'
  );
$$;

create or replace function public.is_moderator()
returns boolean language sql stable security definer set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.user_profiles
    where id = auth.uid()
      and role in ('moderator','administrator')
      and onboarding_status = 'approved'
  );
$$;

create or replace function public.is_approved_verifier()
returns boolean language sql stable security definer set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1
    from public.user_profiles p
    join public.verifier_credentials c on c.user_id = p.id
    left join public.organizations o on o.id = c.organization_id
    where p.id = auth.uid()
      and p.role in (
        'professional_verifier','moderator','administrator',
        'organisation_administrator'
      )
      and p.onboarding_status = 'approved'
      and c.approval_status = 'approved'
      and (c.organization_id is null or o.approved = true)
  );
$$;

create or replace function public.is_approved_verifier_credential(p_credential_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1
    from public.verifier_credentials c
    join public.user_profiles p on p.id = c.user_id
    left join public.organizations o on o.id = c.organization_id
    where c.id = p_credential_id
      and c.approval_status = 'approved'
      and p.role in (
        'professional_verifier','moderator','administrator',
        'organisation_administrator'
      )
      and p.onboarding_status = 'approved'
      and (c.organization_id is null or o.approved = true)
  );
$$;

create or replace function public.is_public_verification(p_verification_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1
    from public.verification_records v
    join public.water_sources s on s.id = v.water_source_id
    where v.id = p_verification_id
      and v.review_status in ('approved','retesting_recommended','outdated')
      and v.approved_by is not null
      and nullif(btrim(v.verification_decision), '') is not null
      and coalesce(v.assessment_date, v.created_at) <= now()
      and (
        v.review_status in ('retesting_recommended','outdated')
        or coalesce(v.assessment_date, v.created_at) >= now() - interval '365 days'
      )
      and s.moderation_status = 'approved'
      and s.activity_status = 'active'
      and s.is_demonstration = false
      and exists (
        select 1 from public.verification_parameters vp
        where vp.verification_record_id = v.id
      )
      and public.is_approved_verifier_credential(v.verifier_credential_id)
  );
$$;

create or replace function public.is_own_source_registration(p_source_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.water_sources
    where id = p_source_id and registered_by = auth.uid()
  );
$$;

create or replace function public.is_own_report(p_report_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.reports
    where id = p_report_id and reporter_id = auth.uid()
  );
$$;

create or replace function public.is_own_observation(p_observation_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.community_observations
    where id = p_observation_id and submitted_by = auth.uid()
  );
$$;

create or replace function public.is_own_follow_up(p_follow_up_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.follow_ups
    where id = p_follow_up_id and submitted_by = auth.uid()
  );
$$;

create or replace function public.is_own_verification(p_verification_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.verification_records
    where id = p_verification_id and reviewer_id = auth.uid()
  );
$$;

create or replace function public.is_own_verifier_credential(p_credential_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1 from public.verifier_credentials
    where id = p_credential_id and user_id = auth.uid()
  );
$$;

create or replace function public.is_own_storage_path(p_path text)
returns boolean
language sql
stable
set search_path = pg_catalog, public, pg_temp
as $$
  select auth.uid() is not null
    and p_path is not null
    and char_length(p_path) between 40 and 500
    and split_part(p_path, '/', 1) = auth.uid()::text
    and p_path !~ '(^/|//|(^|/)\.\.?(/|$)|[[:cntrl:]])';
$$;

create or replace function public.has_own_private_object(
  p_bucket_id text,
  p_path text
) returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select public.is_own_storage_path(p_path)
    and exists (
      select 1
      from storage.objects
      where bucket_id = p_bucket_id
        and name = p_path
    );
$$;

create or replace function public.current_source_verification_status(p_source_id uuid)
returns text
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  latest_status text;
  latest_assessment_at timestamptz;
  latest_has_parameters boolean;
begin
  if not exists (
    select 1
    from public.water_sources
    where id = p_source_id
      and moderation_status = 'approved'
      and activity_status = 'active'
      and is_demonstration = false
  ) then
    return 'not_verified';
  end if;

  select v.review_status,
         coalesce(v.assessment_date, v.created_at),
         exists (
           select 1 from public.verification_parameters vp
           where vp.verification_record_id = v.id
         )
  into latest_status, latest_assessment_at, latest_has_parameters
  from public.verification_records v
  join public.verifier_credentials c on c.id = v.verifier_credential_id
  join public.user_profiles p on p.id = c.user_id
  left join public.organizations o on o.id = c.organization_id
  where v.water_source_id = p_source_id
    and p.role in (
      'professional_verifier','moderator','administrator',
      'organisation_administrator'
    )
    and p.onboarding_status = 'approved'
    and c.approval_status = 'approved'
    and (c.organization_id is null or o.approved = true)
    and coalesce(v.assessment_date, v.created_at) <= now()
    and v.review_status in (
      'pending_review','approved','rejected','retesting_recommended','outdated'
    )
    and (
      v.review_status = 'pending_review'
      or (
        v.approved_by is not null
        and nullif(btrim(v.verification_decision), '') is not null
      )
    )
  order by coalesce(v.assessment_date, v.created_at) desc, v.created_at desc
  limit 1;

  return case
    when latest_status is null then 'not_verified'
    when latest_status = 'pending_review' then 'verification_pending_review'
    when latest_status in ('approved','retesting_recommended','outdated')
      and not latest_has_parameters then 'not_verified'
    when latest_status = 'approved'
      and latest_assessment_at < now() - interval '365 days' then 'outdated'
    when latest_status = 'approved' then 'professionally_verified'
    when latest_status = 'retesting_recommended' then 'retesting_recommended'
    when latest_status = 'outdated' then 'outdated'
    when latest_status = 'rejected' then 'verification_rejected'
    else 'not_verified'
  end;
end;
$$;

create or replace function public.consume_submission_quota(
  p_action_type text,
  p_limit integer default 10
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  allowed_limit integer;
  current_count integer;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  allowed_limit := case p_action_type
    when 'source_registration' then 5
    when 'report' then 10
    when 'community_observation' then 15
    when 'follow_up' then 15
    when 'verifier_credentials' then 3
    when 'verification' then 5
    when 'subscription' then 30
    else null
  end;
  if allowed_limit is null then
    raise exception 'Unsupported submission action';
  end if;
  if p_limit is null or p_limit <> allowed_limit then
    raise exception 'Invalid submission limit for action';
  end if;

  insert into public.submission_rate_limits as current_quota (
    user_id, action_type, window_started_at, submissions
  ) values (
    auth.uid(), p_action_type, now(), 1
  )
  on conflict (user_id, action_type)
  do update set
    window_started_at = case
      when current_quota.window_started_at <= now() - interval '1 hour'
        then now()
      else current_quota.window_started_at
    end,
    submissions = case
      when current_quota.window_started_at <= now() - interval '1 hour'
        then 1
      else current_quota.submissions + 1
    end
  returning submissions
  into current_count;

  if current_count > allowed_limit then
    raise exception 'Submission limit exceeded. Try again later.';
  end if;
end;
$$;

create or replace function public.consume_subscription_quota_trigger()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null or new.user_id is distinct from auth.uid() then
    raise exception 'Subscriptions must belong to the authenticated user';
  end if;

  if exists (
    select 1
    from public.report_subscriptions
    where user_id = auth.uid()
      and water_source_id = new.water_source_id
  ) then
    return new;
  end if;

  perform public.consume_submission_quota('subscription', 30);
  return new;
end;
$$;

drop trigger if exists report_subscriptions_submission_quota on public.report_subscriptions;

create trigger report_subscriptions_submission_quota
before insert on public.report_subscriptions
for each row execute procedure public.consume_subscription_quota_trigger();

create or replace function public.source_accepts_submissions(p_source_id uuid)
returns boolean
language sql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
  select exists (
    select 1
    from public.water_sources
    where id = p_source_id
      and moderation_status = 'approved'
      and activity_status = 'active'
      and is_demonstration = false
  );
$$;

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = pg_catalog, public, pg_temp
as $$
begin
  insert into public.user_profiles (id, display_name)
  values (
    new.id,
    coalesce(
      nullif(left(regexp_replace(
        btrim(coalesce(new.raw_user_meta_data->>'display_name', '')),
        '[[:cntrl:]]', '', 'g'
      ), 80), ''),
      left(split_part(coalesce(new.email, ''), '@', 1), 80)
    )
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

do $$
declare
  legacy_trigger record;
begin
  for legacy_trigger in
    select trigger_row.tgname,
           relation_schema.nspname as schema_name,
           relation_table.relname as table_name
    from pg_trigger trigger_row
    join pg_class relation_table on relation_table.oid = trigger_row.tgrelid
    join pg_namespace relation_schema on relation_schema.oid = relation_table.relnamespace
    where relation_schema.nspname = 'auth'
      and relation_table.relname = 'users'
      and not trigger_row.tgisinternal
      and trigger_row.tgname <> 'on_auth_user_created'
      and pg_get_functiondef(trigger_row.tgfoid) ~* (
        '(insert[[:space:]]+into|update)[[:space:]]+(public[.])?user_profiles|' ||
        'raw_user_meta_data.*role|role.*raw_user_meta_data'
      )
  loop
    execute format(
      'drop trigger %I on %I.%I',
      legacy_trigger.tgname,
      legacy_trigger.schema_name,
      legacy_trigger.table_name
    );
  end loop;
end;
$$;

create or replace function public.set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists sources_set_updated_at on public.water_sources;

create trigger sources_set_updated_at
  before update on public.water_sources
  for each row execute procedure public.set_updated_at();

drop trigger if exists reports_set_updated_at on public.reports;

create trigger reports_set_updated_at
  before update on public.reports
  for each row execute procedure public.set_updated_at();

do $$
declare
  legacy_trigger record;
begin
  for legacy_trigger in
    select trigger_row.tgname,
           relation_schema.nspname as schema_name,
           relation_table.relname as table_name
    from pg_trigger trigger_row
    join pg_class relation_table on relation_table.oid = trigger_row.tgrelid
    join pg_namespace relation_schema on relation_schema.oid = relation_table.relnamespace
    where relation_schema.nspname = 'public'
      and relation_table.relname = any(array[
        'water_sources','reports','community_observations','follow_ups',
        'verification_records','report_status_history','source_timeline_events'
      ])
      and not trigger_row.tgisinternal
      and trigger_row.tgname not in ('sources_set_updated_at','reports_set_updated_at')
      and pg_get_functiondef(trigger_row.tgfoid) ~* (
        'recalculate_source_risk|add_source_timeline_event|' ||
        'source_timeline_events|report_status_history|moderation_records|' ||
        'preliminary_risk|risk_reasons|verification_status'
      )
  loop
    execute format(
      'drop trigger %I on %I.%I',
      legacy_trigger.tgname,
      legacy_trigger.schema_name,
      legacy_trigger.table_name
    );
  end loop;
end;
$$;

create or replace function public.classify_preliminary_risk(p_reason_codes text[])
returns text
language plpgsql
immutable
set search_path = pg_catalog, public, pg_temp
as $$
declare
  score integer := 0;
begin
  if p_reason_codes is not null and exists (
    select 1
    from unnest(p_reason_codes) as submitted(reason_code)
    where submitted.reason_code is null
       or submitted.reason_code not in (
         'appearance_oil','smell_fuel','smell_chemical','pollution_spill',
         'emerging_industrial','appearance_cloudy','appearance_severe',
         'smell_musty','smell_unusual','smell_sewage','pollution_runoff',
         'pollution_sewage','flooding_yes','recent_rain_yes',
         'emerging_plastics','emerging_agriculture'
       )
  ) then
    raise exception 'Unknown risk reason code';
  end if;
  if p_reason_codes is null then return 'Low'; end if;

  if 'appearance_oil' = any(p_reason_codes)
     or 'smell_fuel' = any(p_reason_codes)
     or 'smell_chemical' = any(p_reason_codes)
     or 'pollution_spill' = any(p_reason_codes)
     or 'emerging_industrial' = any(p_reason_codes) then
    return 'High';
  end if;

  if 'appearance_cloudy' = any(p_reason_codes) then score := score + 1; end if;
  if 'appearance_severe' = any(p_reason_codes) then score := score + 2; end if;
  if 'smell_musty' = any(p_reason_codes) then score := score + 1; end if;
  if 'smell_unusual' = any(p_reason_codes) then score := score + 2; end if;
  if 'smell_sewage' = any(p_reason_codes) then score := score + 3; end if;
  if 'pollution_runoff' = any(p_reason_codes) then score := score + 2; end if;
  if 'pollution_sewage' = any(p_reason_codes) then score := score + 3; end if;
  if 'flooding_yes' = any(p_reason_codes) then score := score + 3; end if;
  if 'recent_rain_yes' = any(p_reason_codes) then score := score + 1; end if;
  if 'emerging_plastics' = any(p_reason_codes) then score := score + 3; end if;
  if 'emerging_agriculture' = any(p_reason_codes) then score := score + 3; end if;

  if score >= 6 then return 'High';
  elsif score >= 3 then return 'Medium';
  else return 'Low';
  end if;
end;
$$;

create or replace function public.recalculate_source_risk(p_source_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  public_high boolean;
  public_medium boolean;
  aggregated_reasons text[];
begin
  perform 1
  from public.water_sources
  where id = p_source_id
  for update;
  if not found then
    return;
  end if;

  select exists (
    select 1 from public.reports
    where water_source_id = p_source_id
      and visibility = 'public'
      and status <> 'archived'
      and exists (
        select 1 from public.water_sources s
        where s.id = p_source_id
          and s.moderation_status = 'approved'
          and s.activity_status = 'active'
          and s.is_demonstration = false
      )
      and preliminary_risk = 'High'
  ) into public_high;

  select exists (
    select 1 from public.reports
    where water_source_id = p_source_id
      and visibility = 'public'
      and status <> 'archived'
      and exists (
        select 1 from public.water_sources s
        where s.id = p_source_id
          and s.moderation_status = 'approved'
          and s.activity_status = 'active'
          and s.is_demonstration = false
      )
      and preliminary_risk = 'Medium'
  ) into public_medium;

  select coalesce(array_agg(distinct reason), '{}')
  into aggregated_reasons
  from public.reports r
  cross join lateral unnest(r.risk_reasons) reason
  where r.water_source_id = p_source_id
    and r.visibility = 'public'
    and r.status <> 'archived'
    and exists (
      select 1 from public.water_sources s
      where s.id = p_source_id
        and s.moderation_status = 'approved'
        and s.activity_status = 'active'
        and s.is_demonstration = false
    );

  update public.water_sources
  set preliminary_risk = case
        when public_high then 'High'
        when public_medium then 'Medium'
        else 'Low'
      end,
      risk_reasons = aggregated_reasons,
      updated_at = now()
  where id = p_source_id;
end;
$$;

create or replace function public.add_source_timeline_event(
  p_source_id uuid,
  p_report_id uuid,
  p_event_type text,
  p_description text,
  p_is_public boolean,
  p_actor_id uuid,
  p_organization_id uuid,
  p_owner_id uuid
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  event_id uuid;
begin
  insert into public.source_timeline_events (
    water_source_id, report_id, event_type, description,
    actor_id, owner_id, organization_id, is_public
  ) values (
    p_source_id, p_report_id, p_event_type, p_description,
    p_actor_id, p_owner_id, p_organization_id, p_is_public
  ) returning id into event_id;
  return event_id;
end;
$$;

create or replace function public.add_source_timeline_event(
  p_source_id uuid,
  p_report_id uuid,
  p_event_type text,
  p_description text,
  p_is_public boolean default false,
  p_actor_id uuid default null,
  p_organization_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  return public.add_source_timeline_event(
    p_source_id, p_report_id, p_event_type, p_description,
    p_is_public, p_actor_id, p_organization_id, null
  );
end;
$$;

create or replace function public.notify_source_subscribers(
  p_source_id uuid,
  p_event_type text,
  p_event_key text,
  p_title text,
  p_body text,
  p_report_id uuid default null
) returns integer
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  inserted_count integer;
begin
  if p_event_type is null or p_event_type not in (
    'report_approved','observation_approved','follow_up_approved',
    'verification_reviewed'
  ) then
    raise exception 'Unsupported subscriber notification event';
  end if;
  if p_event_key is null or btrim(p_event_key) = ''
     or char_length(p_event_key) > 160
     or p_title is null or btrim(p_title) = ''
     or char_length(p_title) > 120
     or p_body is null or btrim(p_body) = ''
     or char_length(p_body) > 500 then
    raise exception 'Notification fields are invalid';
  end if;
  if not exists (
    select 1
    from public.water_sources
    where id = p_source_id
      and moderation_status = 'approved'
      and activity_status = 'active'
      and is_demonstration = false
  ) then
    raise exception 'Notifications require a public active source';
  end if;
  if p_report_id is not null and not exists (
    select 1 from public.reports
    where id = p_report_id
      and water_source_id = p_source_id
      and visibility = 'public'
      and status <> 'archived'
  ) then
    raise exception 'Notification report is not public on the supplied source';
  end if;

  insert into public.notifications (
    user_id, water_source_id, report_id, event_type, event_key, title, body
  )
  select rs.user_id, p_source_id, p_report_id, p_event_type, p_event_key,
         btrim(p_title), btrim(p_body)
  from public.report_subscriptions rs
  where rs.water_source_id = p_source_id
    and rs.notifications_enabled = true
  on conflict (user_id, event_key) where event_key is not null
  do nothing;
  get diagnostics inserted_count = row_count;
  return inserted_count;
end;
$$;

create or replace function public.register_water_source(
  p_name text,
  p_source_type text,
  p_state text,
  p_lga text,
  p_community text,
  p_lat numeric,
  p_lng numeric
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  perform public.consume_submission_quota('source_registration', 5);
  if p_name is null or btrim(p_name) = ''
     or p_community is null or btrim(p_community) = ''
     or p_state is null or btrim(p_state) = ''
     or p_source_type is null then
    raise exception 'Source name, type, community, and state are required';
  end if;
  if char_length(p_name) > 120 or char_length(p_community) > 120 or char_length(p_state) > 80 then
    raise exception 'Source fields exceed maximum length';
  end if;
  if char_length(coalesce(p_lga, '')) > 120 then
    raise exception 'Source LGA exceeds maximum length';
  end if;
  if (p_lat is null) <> (p_lng is null)
     or (p_lat is not null and (p_lat < -90 or p_lat > 90))
     or (p_lng is not null and (p_lng < -180 or p_lng > 180)) then
    raise exception 'Coordinates must be a valid latitude/longitude pair';
  end if;
  if p_source_type not in ('River','Stream','Well','Borehole','Tap','Pond','Lake','Other') then
    raise exception 'Invalid source type';
  end if;

  insert into public.water_sources (
    name, source_type, state, lga, community,
    approximate_lat, approximate_lng, registered_by,
    preliminary_risk, moderation_status
  ) values (
    btrim(p_name), p_source_type, btrim(p_state), nullif(btrim(p_lga),''),
    btrim(p_community), p_lat, p_lng, auth.uid(),
    'Low', 'pending'
  ) returning id into source_id;

  perform public.add_source_timeline_event(
    source_id, null, 'source_registered',
    'Source registration submitted for moderation.',
    false, auth.uid(), null, auth.uid()
  );
  return source_id;
end;
$$;

create or replace function public.submit_report(
  p_water_source_id uuid,
  p_title text,
  p_observations text,
  p_reason_codes text[],
  p_visibility text,
  p_idempotency_key text default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  report_id uuid;
  existing_source_id uuid;
  classified text;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  if p_title is null or btrim(p_title) = ''
     or p_observations is null or btrim(p_observations) = '' then
    raise exception 'Report title and observations are required';
  end if;
  if char_length(p_title) > 140 or char_length(p_observations) > 3000 then
    raise exception 'Report fields exceed maximum length';
  end if;
  if p_visibility is null or p_visibility not in ('public','private') then
    raise exception 'Invalid visibility';
  end if;
  p_idempotency_key := nullif(btrim(p_idempotency_key), '');
  if char_length(p_idempotency_key) > 128 then
    raise exception 'Idempotency key exceeds maximum length';
  end if;

  if not public.community_source_accepts_submissions(p_water_source_id) then
    raise exception 'Water source is not approved or is unavailable';
  end if;

  if p_idempotency_key is not null then
    perform pg_advisory_xact_lock(
      hashtext(auth.uid()::text),
      hashtext(p_idempotency_key)
    );
    select id, water_source_id
    into report_id, existing_source_id
    from public.reports
    where reporter_id = auth.uid()
      and idempotency_key = p_idempotency_key;
    if report_id is not null then
      if existing_source_id <> p_water_source_id then
        raise exception 'Idempotency key was already used for a different source';
      end if;
      return report_id;
    end if;
  end if;

  perform public.consume_submission_quota('report', 10);
  classified := public.classify_preliminary_risk(p_reason_codes);

  insert into public.reports (
    idempotency_key, water_source_id, reporter_id,
    title, observations, preliminary_risk, risk_reasons,
    status, visibility
  ) values (
    p_idempotency_key, p_water_source_id, auth.uid(),
    btrim(p_title), btrim(p_observations),
    classified, coalesce(p_reason_codes, '{}'),
    'submitted',
    case when p_visibility = 'private' then 'private' else 'under_moderation' end
  )
  on conflict (reporter_id, idempotency_key)
    where idempotency_key is not null
  do nothing
  returning id into report_id;

  if report_id is null then
    select id, water_source_id
    into report_id, existing_source_id
    from public.reports
    where reporter_id = auth.uid()
      and idempotency_key = p_idempotency_key;
    if report_id is null or existing_source_id <> p_water_source_id then
      raise exception 'Report idempotency conflict could not be resolved';
    end if;
    return report_id;
  end if;

  insert into public.report_status_history (
    report_id, actor_id, previous_status, new_status, explanation, is_public
  ) values (
    report_id, auth.uid(), null, 'submitted',
    'Community report submitted. Public visibility requires moderation.',
    false
  );

  perform public.add_source_timeline_event(
    p_water_source_id, report_id, 'report_submitted',
    'A community report was submitted and is pending moderation.',
    false, auth.uid(), null, auth.uid()
  );
  return report_id;
end;
$$;

create or replace function public.submit_community_observation(
  p_source_id uuid,
  p_report_id uuid,
  p_observation_type text,
  p_observations text,
  p_evidence_path text default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  observation_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  perform public.consume_submission_quota('community_observation', 15);
  if p_observations is null or btrim(p_observations) = ''
     or p_observation_type is null or btrim(p_observation_type) = '' then
    raise exception 'Observation text and type are required';
  end if;
  if char_length(p_observations) > 3000
     or char_length(p_observation_type) > 80
     or char_length(coalesce(p_evidence_path, '')) > 500 then
    raise exception 'Observation fields exceed maximum length';
  end if;
  if p_evidence_path is not null
     and not public.has_own_private_object(
       'community-observation-evidence', p_evidence_path
     ) then
    raise exception 'Evidence object must exist in the private observation bucket and belong to the authenticated user';
  end if;
  if not public.community_source_accepts_submissions(p_source_id) then
    raise exception 'Water source is not eligible for submissions';
  end if;
  if p_report_id is not null and not exists (
    select 1
    from public.reports
    where id = p_report_id
      and water_source_id = p_source_id
      and status <> 'archived'
      and (visibility = 'public' or reporter_id = auth.uid())
  ) then
    raise exception 'Report does not belong to this source or is unavailable';
  end if;
  insert into public.community_observations (
    water_source_id, report_id, submitted_by,
    observations, observation_type, evidence_path, moderation_status
  ) values (
    p_source_id, p_report_id, auth.uid(),
    btrim(p_observations), btrim(p_observation_type),
    p_evidence_path, 'pending'
  ) returning id into observation_id;

  perform public.add_source_timeline_event(
    p_source_id, p_report_id, 'observation_submitted',
    'A community observation was submitted and is pending moderation.',
    false, auth.uid(), null, auth.uid()
  );
  return observation_id;
end;
$$;

create or replace function public.submit_follow_up(
  p_source_id uuid,
  p_report_id uuid,
  p_parameter text,
  p_measurement_value text,
  p_units text,
  p_testing_method text,
  p_evidence_path text default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  follow_up_id uuid;
begin
  if auth.uid() is null then raise exception 'Authentication required'; end if;
  perform public.consume_submission_quota('follow_up', 15);
  if p_parameter is null or btrim(p_parameter) = ''
     or p_measurement_value is null or btrim(p_measurement_value) = '' then
    raise exception 'Follow-up parameter and measurement are required';
  end if;
  if not public.community_source_accepts_submissions(p_source_id) then
    raise exception 'Water source is not eligible for submissions';
  end if;
  if p_report_id is not null and not exists (
    select 1
    from public.reports
    where id = p_report_id and water_source_id = p_source_id
      and status <> 'archived'
      and (visibility = 'public' or reporter_id = auth.uid())
  ) then
    raise exception 'Report does not belong to the supplied source or is unavailable';
  end if;
  if p_evidence_path is not null
     and not public.has_own_private_object('follow-up-evidence', p_evidence_path) then
    raise exception 'Evidence object must exist in the private follow-up bucket and belong to the authenticated user';
  end if;
  if char_length(coalesce(p_parameter,'')) > 120
     or char_length(coalesce(p_measurement_value,'')) > 120
     or char_length(coalesce(p_units,'')) > 60
     or char_length(coalesce(p_testing_method,'')) > 160
     or char_length(coalesce(p_evidence_path,'')) > 500 then
    raise exception 'Follow-up fields exceed maximum length';
  end if;
  insert into public.follow_ups (
    water_source_id, report_id, submitted_by,
    parameter, measurement_value, units, testing_method,
    evidence_path, moderation_status
  ) values (
    p_source_id, p_report_id, auth.uid(),
    p_parameter, p_measurement_value, p_units, p_testing_method,
    p_evidence_path, 'pending'
  ) returning id into follow_up_id;

  perform public.add_source_timeline_event(
    p_source_id, p_report_id, 'follow_up_submitted',
    'A follow-up record was submitted and is pending moderation.',
    false, auth.uid(), null, auth.uid()
  );
  return follow_up_id;
end;
$$;

create or replace function public.approve_community_observation(p_observation_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  report_id uuid;
  observation_owner uuid;
  observation_is_public boolean;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  select water_source_id, report_id, submitted_by
  into source_id, report_id, observation_owner
  from public.community_observations
  where id = p_observation_id
  for update;
  if source_id is null then
    raise exception 'Observation not found';
  end if;
  if observation_owner = auth.uid()
     or exists (
       select 1 from public.water_sources
       where id = source_id and registered_by = auth.uid()
     )
     or (
       report_id is not null
       and exists (
         select 1 from public.reports
         where id = report_id and reporter_id = auth.uid()
       )
     ) then
    raise exception 'Moderators cannot approve their own source or observation';
  end if;
  if not public.source_accepts_submissions(source_id)
     or not exists (
       select 1
       from public.community_observations
       where id = p_observation_id
         and moderation_status = 'pending'
     ) then
    raise exception 'Observation is not eligible for approval';
  end if;
  if report_id is not null and exists (
    select 1
    from public.reports
    where id = report_id
      and status = 'archived'
  ) then
    raise exception 'Linked report is archived';
  end if;
  update public.community_observations
  set moderation_status = 'approved'
  where id = p_observation_id
    and moderation_status = 'pending';
  observation_is_public := report_id is null or exists (
    select 1 from public.reports
    where id = report_id and visibility = 'public' and status <> 'archived'
  );
  perform public.add_source_timeline_event(
    source_id, report_id, 'observation_approved',
    'A community observation was approved for public display.',
    observation_is_public, auth.uid(), null, observation_owner
  );
  if observation_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, report_id, event_type, event_key, title, body
    ) values (
      observation_owner, source_id, report_id, 'observation_approved',
      'observation_approved:' || p_observation_id::text,
      'Your observation was reviewed',
      case when observation_is_public then
        'Your observation was approved for public display.'
      else
        'Your observation was approved for its private report.'
      end
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
  if observation_is_public then
    perform public.notify_source_subscribers(
      source_id, 'observation_approved',
      'observation_approved:' || p_observation_id::text,
      'Community observation approved',
      'A community observation for a followed water source was approved.',
      report_id
    );
  end if;
end;
$$;

create or replace function public.approve_follow_up(p_follow_up_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  report_id uuid;
  follow_up_owner uuid;
  follow_up_is_public boolean;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  select water_source_id, report_id, submitted_by
  into source_id, report_id, follow_up_owner
  from public.follow_ups
  where id = p_follow_up_id
  for update;
  if source_id is null then
    raise exception 'Follow-up not found';
  end if;
  if follow_up_owner = auth.uid()
     or exists (
       select 1 from public.water_sources
       where id = source_id and registered_by = auth.uid()
     )
     or (
       report_id is not null
       and exists (
         select 1 from public.reports
         where id = report_id and reporter_id = auth.uid()
       )
     ) then
    raise exception 'Moderators cannot approve their own source or follow-up';
  end if;
  if not public.source_accepts_submissions(source_id)
     or not exists (
       select 1
       from public.follow_ups
       where id = p_follow_up_id
         and moderation_status = 'pending'
     ) then
    raise exception 'Follow-up is not eligible for approval';
  end if;
  if report_id is not null and exists (
    select 1
    from public.reports
    where id = report_id
      and status = 'archived'
  ) then
    raise exception 'Linked report is archived';
  end if;
  update public.follow_ups
  set moderation_status = 'approved'
  where id = p_follow_up_id
    and moderation_status = 'pending';
  follow_up_is_public := report_id is null or exists (
    select 1 from public.reports
    where id = report_id and visibility = 'public' and status <> 'archived'
  );
  perform public.add_source_timeline_event(
    source_id, report_id, 'follow_up_approved',
    'A follow-up record was approved for public display.',
    follow_up_is_public, auth.uid(), null, follow_up_owner
  );
  if follow_up_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, report_id, event_type, event_key, title, body
    ) values (
      follow_up_owner, source_id, report_id, 'follow_up_approved',
      'follow_up_approved:' || p_follow_up_id::text,
      'Your follow-up was reviewed',
      case when follow_up_is_public then
        'Your follow-up was approved for public display.'
      else
        'Your follow-up was approved for its private report.'
      end
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
  if follow_up_is_public then
    perform public.notify_source_subscribers(
      source_id, 'follow_up_approved',
      'follow_up_approved:' || p_follow_up_id::text,
      'Community follow-up approved',
      'A follow-up for a followed water source was approved.',
      report_id
    );
  end if;
end;
$$;

create or replace function public.approve_report(p_report_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  previous_status text;
  current_visibility text;
  report_owner uuid;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;

  select water_source_id, status, visibility, reporter_id
  into source_id, previous_status, current_visibility, report_owner
  from public.reports where id = p_report_id
  for update;
  if source_id is null then
    raise exception 'Report not found';
  end if;
  if report_owner = auth.uid()
     or exists (
       select 1 from public.water_sources
       where id = source_id and registered_by = auth.uid()
     ) then
    raise exception 'Moderators cannot approve their own source or report';
  end if;
  if current_visibility <> 'under_moderation'
     or previous_status not in ('submitted','awaiting_review','under_review')
     or not public.source_accepts_submissions(source_id) then
    raise exception 'Report is not eligible for public approval';
  end if;

  update public.reports
  set visibility = 'public', status = 'received', updated_at = now()
  where id = p_report_id;

  perform public.recalculate_source_risk(source_id);
  insert into public.moderation_records (
    water_source_id, report_id, moderator_id, action, reason
  ) values (
    source_id, p_report_id, auth.uid(), 'approved', 'Approved for public discovery.'
  );
  insert into public.report_status_history (
    report_id, actor_id, previous_status, new_status, explanation, is_public
  ) values (
    p_report_id, auth.uid(), previous_status, 'received',
    'Report approved for public discovery.',
    true
  );
  perform public.add_source_timeline_event(
    source_id, p_report_id, 'report_approved',
    'A community report was approved for public discovery.',
    true, auth.uid(), null, report_owner
  );
  perform public.notify_source_subscribers(
    source_id, 'report_approved', 'report_approved:' || p_report_id::text,
    'Community report approved',
    'A community report for a followed water source was approved.',
    p_report_id
  );
  if report_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, report_id, event_type, event_key, title, body
    ) values (
      report_owner, source_id, p_report_id, 'report_approved',
      'report_approved:' || p_report_id::text,
      'Your report was approved',
      'Your community report was approved for public discovery.'
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
end;
$$;

create or replace function public.reject_report(p_report_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  current_visibility text;
  current_status text;
  previous_status text;
  report_owner uuid;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  select water_source_id, visibility, status, reporter_id
  into source_id, current_visibility, current_status, report_owner
  from public.reports where id = p_report_id
  for update;
  if source_id is null then
    raise exception 'Report not found';
  end if;
  if report_owner = auth.uid()
     or exists (
       select 1 from public.water_sources
       where id = source_id and registered_by = auth.uid()
     ) then
    raise exception 'Moderators cannot reject their own source or report';
  end if;
  if current_visibility not in ('under_moderation','private')
     or current_status = 'archived' then
    raise exception 'Report is not eligible for rejection';
  end if;
  if p_reason is null or btrim(p_reason) = '' or char_length(p_reason) > 1000 then
    raise exception 'A rejection reason of at most 1000 characters is required';
  end if;
  previous_status := current_status;

  update public.reports
  set visibility = 'under_moderation', status = 'archived', updated_at = now()
  where id = p_report_id;
  insert into public.moderation_records (
    water_source_id, report_id, moderator_id, action, reason
  ) values (
    source_id, p_report_id, auth.uid(), 'rejected', btrim(p_reason)
  );
  insert into public.report_status_history (
    report_id, actor_id, previous_status, new_status, explanation, is_public
  ) values (
    p_report_id, auth.uid(), previous_status, 'archived',
    'Report rejected after moderator review.', false
  );
  if report_owner is not null then
    insert into public.submission_review_outcomes (
      target_type, target_id, owner_id, water_source_id, report_id,
      reviewer_id, outcome, applicant_reason
    ) values (
      'report', p_report_id, report_owner, source_id, p_report_id,
      auth.uid(), 'rejected', 'The report was rejected after moderator review.'
    );
  end if;
  perform public.add_source_timeline_event(
    source_id, p_report_id, 'report_rejected',
    'A community report was not approved after moderation.',
    false, auth.uid(), null, report_owner
  );
  if report_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, report_id, event_type, event_key, title, body
    ) values (
      report_owner, source_id, p_report_id, 'report_rejected',
      'report_rejected:' || p_report_id::text,
      'Your report was not approved',
      'The report was rejected after moderator review. Details are available in your private review outcomes.'
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
  perform public.recalculate_source_risk(source_id);
end;
$$;

create or replace function public.correct_report(
  p_report_id uuid,
  p_reason_codes text[],
  p_reason text
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  classified text;
  current_status text;
  report_owner uuid;
  previous_risk text;
  previous_reasons text[];
  next_reasons text[];
  report_visibility text;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  select water_source_id, status, reporter_id, preliminary_risk,
         risk_reasons, visibility
  into source_id, current_status, report_owner, previous_risk,
       previous_reasons, report_visibility
  from public.reports
  where id = p_report_id
  for update;
  if source_id is null then
    raise exception 'Report not found';
  end if;
  if report_owner = auth.uid()
     or exists (
       select 1 from public.water_sources
       where id = source_id and registered_by = auth.uid()
     ) then
    raise exception 'Moderators cannot correct their own source or report';
  end if;
  if current_status = 'archived' then
    raise exception 'Archived reports cannot be corrected';
  end if;
  if p_reason is null or btrim(p_reason) = '' or char_length(p_reason) > 1000 then
    raise exception 'A correction reason of at most 1000 characters is required';
  end if;

  classified := public.classify_preliminary_risk(p_reason_codes);
  next_reasons := coalesce(p_reason_codes, '{}');
  update public.reports
  set preliminary_risk = classified,
      risk_reasons = next_reasons,
      updated_at = now()
  where id = p_report_id;

  perform public.recalculate_source_risk(source_id);
  insert into public.report_status_history (
    report_id, actor_id, previous_status, new_status, explanation, is_public
  ) values (
    p_report_id, auth.uid(), current_status, current_status,
    jsonb_build_object(
      'event', 'report_corrected',
      'applicant_explanation', 'The preliminary observation-based risk classification was corrected after moderator review.',
      'previous_risk', previous_risk,
      'new_risk', classified,
      'previous_reason_codes', previous_reasons,
      'new_reason_codes', next_reasons
    )::text,
    false
  );
  insert into public.moderation_records (
    water_source_id, report_id, moderator_id, action, reason
  ) values (
    source_id, p_report_id, auth.uid(), 'requested_changes', btrim(p_reason)
  );
  if report_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, report_id, event_type, event_key, title, body
    ) values (
      report_owner, source_id, p_report_id, 'report_corrected',
      'report_corrected:' || p_report_id::text,
      'Your report risk classification was corrected',
      'A moderator corrected the preliminary observation-based risk classification.'
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
  perform public.add_source_timeline_event(
    source_id,
    p_report_id,
    'report_corrected',
    'A moderator corrected the preliminary observation-based risk classification from ' ||
      previous_risk || ' to ' || classified || '.',
    report_visibility = 'public'
      and exists (
        select 1
        from public.water_sources s
        where s.id = source_id
          and s.moderation_status = 'approved'
          and s.activity_status = 'active'
          and s.is_demonstration = false
      ),
    auth.uid(),
    null,
    report_owner
  );
end;
$$;

create or replace function public.archive_report(p_report_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  current_status text;
  report_owner uuid;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  select water_source_id, status, reporter_id
  into source_id, current_status, report_owner
  from public.reports
  where id = p_report_id
  for update;
  if source_id is null then
    raise exception 'Report not found';
  end if;
  if report_owner = auth.uid()
     or exists (
       select 1 from public.water_sources
       where id = source_id and registered_by = auth.uid()
     ) then
    raise exception 'Moderators cannot archive their own source or report';
  end if;
  if current_status = 'archived' then
    raise exception 'Report is already archived';
  end if;
  if p_reason is null or btrim(p_reason) = '' or char_length(p_reason) > 1000 then
    raise exception 'An archive reason of at most 1000 characters is required';
  end if;

  update public.reports
  set visibility = 'under_moderation',
      status = 'archived',
      updated_at = now()
  where id = p_report_id;

  insert into public.moderation_records (
    water_source_id, report_id, moderator_id, action, reason
  ) values (
    source_id, p_report_id, auth.uid(), 'archived', btrim(p_reason)
  );
  insert into public.report_status_history (
    report_id, actor_id, previous_status, new_status, explanation, is_public
  ) values (
    p_report_id, auth.uid(), current_status, 'archived',
    'Report archived after moderator review.', false
  );
  if report_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, report_id, event_type, event_key, title, body
    ) values (
      report_owner, source_id, p_report_id, 'report_archived',
      'report_archived:' || p_report_id::text,
      'Your report was archived',
      'A moderator archived your report after review.'
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
  perform public.recalculate_source_risk(source_id);
end;
$$;

create or replace function public.approve_water_source(p_source_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  approved_source_id uuid;
  source_owner uuid;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  update public.water_sources
  set moderation_status = 'approved', activity_status = 'active', updated_at = now()
  where id = p_source_id
    and moderation_status = 'pending'
    and activity_status = 'active'
  returning id, registered_by into approved_source_id, source_owner;
  if approved_source_id is null then
    raise exception 'Water source is not eligible for approval';
  end if;
  if source_owner = auth.uid() then
    raise exception 'Moderators cannot approve their own source registration';
  end if;
  insert into public.moderation_records (
    water_source_id, moderator_id, action, reason
  ) values (
    p_source_id, auth.uid(), 'approved', 'Source approved for public discovery.'
  );
  perform public.add_source_timeline_event(
    p_source_id, null, 'source_approved',
    'The water source was approved for public discovery.',
    true, auth.uid(), null
  );
  perform public.recalculate_source_risk(p_source_id);
  perform public.recalculate_source_verification(p_source_id);
  if source_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, event_type, event_key, title, body
    ) values (
      source_owner, p_source_id, 'source_approved',
      'source_approved:' || p_source_id::text,
      'Your source registration was approved',
      'Your water source is approved for community reporting.'
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
end;
$$;

create or replace function public.reject_water_source(
  p_source_id uuid,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_owner uuid;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  if p_reason is null or btrim(p_reason) = '' or char_length(p_reason) > 1000 then
    raise exception 'A rejection reason of at most 1000 characters is required';
  end if;
  select registered_by into source_owner
  from public.water_sources
  where id = p_source_id
    and moderation_status = 'pending'
    and activity_status <> 'archived'
  for update;
  if not found then
    raise exception 'Water source is not eligible for rejection';
  end if;
  if source_owner = auth.uid() then
    raise exception 'Moderators cannot reject their own source registration';
  end if;

  update public.water_sources
  set moderation_status = 'rejected',
      activity_status = 'archived',
      updated_at = now()
  where id = p_source_id;
  insert into public.moderation_records (
    water_source_id, moderator_id, action, reason
  ) values (p_source_id, auth.uid(), 'rejected', btrim(p_reason));
  if source_owner is not null then
    insert into public.submission_review_outcomes (
      target_type, target_id, owner_id, water_source_id,
      reviewer_id, outcome, applicant_reason
    ) values (
      'water_source', p_source_id, source_owner, p_source_id,
      auth.uid(), 'rejected', 'The source registration was rejected after moderator review.'
    );
  end if;
  perform public.add_source_timeline_event(
    p_source_id, null, 'source_rejected',
    'The source registration was not approved.',
    false, auth.uid(), null, source_owner
  );
  perform public.recalculate_source_risk(p_source_id);
  perform public.recalculate_source_verification(p_source_id);
  if source_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, event_type, event_key, title, body
    ) values (
      source_owner, p_source_id, 'source_rejected',
      'source_rejected:' || p_source_id::text,
      'Your source registration was not approved',
      'The source registration was rejected after moderator review. Details are available in your private review outcomes.'
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
end;
$$;

create or replace function public.reject_community_observation(
  p_observation_id uuid,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  report_id uuid;
  observation_owner uuid;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  if p_reason is null or btrim(p_reason) = '' or char_length(p_reason) > 1000 then
    raise exception 'A rejection reason of at most 1000 characters is required';
  end if;
  select water_source_id, report_id, submitted_by
  into source_id, report_id, observation_owner
  from public.community_observations
  where id = p_observation_id and moderation_status = 'pending'
  for update;
  if not found then
    raise exception 'Observation is not eligible for rejection';
  end if;
  if observation_owner = auth.uid()
     or exists (
       select 1 from public.water_sources
       where id = source_id and registered_by = auth.uid()
     )
     or (
       report_id is not null
       and exists (
         select 1 from public.reports
         where id = report_id and reporter_id = auth.uid()
       )
     ) then
    raise exception 'Moderators cannot reject their own source or observation';
  end if;
  update public.community_observations
  set moderation_status = 'rejected'
  where id = p_observation_id;
  insert into public.moderation_records (
    water_source_id, moderator_id, action, reason
  ) values (source_id, auth.uid(), 'rejected', btrim(p_reason));
  if observation_owner is not null then
    insert into public.submission_review_outcomes (
      target_type, target_id, owner_id, water_source_id, report_id,
      reviewer_id, outcome, applicant_reason
    ) values (
      'community_observation', p_observation_id, observation_owner,
      source_id, report_id, auth.uid(), 'rejected', 'The observation was rejected after moderator review.'
    );
  end if;
  perform public.add_source_timeline_event(
    source_id, report_id, 'observation_rejected',
    'A submitted observation was not approved.',
    false, auth.uid(), null, observation_owner
  );
  if observation_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, report_id, event_type, event_key, title, body
    ) values (
      observation_owner, source_id, report_id, 'observation_rejected',
      'observation_rejected:' || p_observation_id::text,
      'Your observation was not approved',
      'The observation was rejected after moderator review. Details are available in your private review outcomes.'
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
end;
$$;

create or replace function public.reject_follow_up(
  p_follow_up_id uuid,
  p_reason text
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  report_id uuid;
  follow_up_owner uuid;
begin
  if not public.is_moderator() then
    raise exception 'Moderator permission required';
  end if;
  if p_reason is null or btrim(p_reason) = '' or char_length(p_reason) > 1000 then
    raise exception 'A rejection reason of at most 1000 characters is required';
  end if;
  select water_source_id, report_id, submitted_by
  into source_id, report_id, follow_up_owner
  from public.follow_ups
  where id = p_follow_up_id and moderation_status = 'pending'
  for update;
  if not found then
    raise exception 'Follow-up is not eligible for rejection';
  end if;
  if follow_up_owner = auth.uid()
     or exists (
       select 1 from public.water_sources
       where id = source_id and registered_by = auth.uid()
     )
     or (
       report_id is not null
       and exists (
         select 1 from public.reports
         where id = report_id and reporter_id = auth.uid()
       )
     ) then
    raise exception 'Moderators cannot reject their own source or follow-up';
  end if;
  update public.follow_ups
  set moderation_status = 'rejected'
  where id = p_follow_up_id;
  insert into public.moderation_records (
    water_source_id, report_id, moderator_id, action, reason
  ) values (source_id, report_id, auth.uid(), 'rejected', btrim(p_reason));
  if follow_up_owner is not null then
    insert into public.submission_review_outcomes (
      target_type, target_id, owner_id, water_source_id, report_id,
      reviewer_id, outcome, applicant_reason
    ) values (
      'follow_up', p_follow_up_id, follow_up_owner,
      source_id, report_id, auth.uid(), 'rejected', 'The follow-up was rejected after moderator review.'
    );
  end if;
  perform public.add_source_timeline_event(
    source_id, report_id, 'follow_up_rejected',
    'A submitted follow-up was not approved.',
    false, auth.uid(), null, follow_up_owner
  );
  if follow_up_owner is not null then
    insert into public.notifications (
      user_id, water_source_id, report_id, event_type, event_key, title, body
    ) values (
      follow_up_owner, source_id, report_id, 'follow_up_rejected',
      'follow_up_rejected:' || p_follow_up_id::text,
      'Your follow-up was not approved',
      'The follow-up was rejected after moderator review. Details are available in your private review outcomes.'
    )
    on conflict (user_id, event_key) where event_key is not null
    do nothing;
  end if;
end;
$$;

create or replace function public.submit_verifier_credentials(
  p_verifier_name text,
  p_professional_role text,
  p_credentials text,
  p_document_path text,
  p_organization_id uuid default null
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  credential_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  perform public.consume_submission_quota('verifier_credentials', 3);
  if p_verifier_name is null or btrim(p_verifier_name) = ''
     or p_professional_role is null or btrim(p_professional_role) = ''
     or p_credentials is null or btrim(p_credentials) = ''
     or p_document_path is null or btrim(p_document_path) = '' then
    raise exception 'Verifier name, professional role, credentials, and document are required';
  end if;
  if char_length(p_verifier_name) > 120
     or char_length(p_professional_role) > 120
     or char_length(p_credentials) > 2000
     or char_length(p_document_path) > 500 then
    raise exception 'Verifier credential fields exceed maximum length';
  end if;
  if not public.has_own_private_object(
    'verifier-credential-documents', p_document_path
  ) then
    raise exception 'Credential document must exist in its private bucket and belong to the authenticated user';
  end if;
  if p_organization_id is not null and not exists (
    select 1
    from public.organizations
    where id = p_organization_id
      and approved = true
  ) then
    raise exception 'Organisation is not approved';
  end if;
  insert into public.verifier_credentials (
    user_id, organization_id, verifier_name, professional_role,
    credentials, document_path, approval_status
  ) values (
    auth.uid(), p_organization_id, btrim(p_verifier_name),
    btrim(p_professional_role), btrim(p_credentials), btrim(p_document_path), 'pending'
  ) returning id into credential_id;
  return credential_id;
end;
$$;

create or replace function public.approve_verifier_credentials(
  p_credential_id uuid,
  p_approved boolean,
  p_reason text default null
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  credential_user uuid;
  credential_status text;
  credential_organization_id uuid;
begin
  if not public.is_administrator() then
    raise exception 'Administrator permission required';
  end if;
  if p_approved is null
     or char_length(coalesce(p_reason, '')) > 1000
     or (not p_approved and (p_reason is null or btrim(p_reason) = '')) then
    raise exception 'Invalid credential approval decision';
  end if;
  select user_id, approval_status, organization_id
  into credential_user, credential_status, credential_organization_id
  from public.verifier_credentials where id = p_credential_id
  for update;
  if credential_user is null then
    raise exception 'Credential not found';
  end if;
  if credential_user = auth.uid() then
    raise exception 'Administrators cannot approve their own verifier credentials';
  end if;
  if credential_status <> 'pending' then
    raise exception 'Verifier credential is not pending approval';
  end if;
  if p_approved and credential_organization_id is not null and not exists (
    select 1
    from public.organizations
    where id = credential_organization_id
      and approved = true
  ) then
    raise exception 'Verifier organisation is not approved';
  end if;

  update public.verifier_credentials
  set approval_status = case when p_approved then 'approved' else 'rejected' end,
      approved_by = case when p_approved then auth.uid() else approved_by end,
      approved_at = case when p_approved then now() else approved_at end
  where id = p_credential_id;

  if p_approved then
    update public.user_profiles
    set role = case
          when role = 'community_member' then 'professional_verifier'
          else role
        end,
        onboarding_status = case
          when role in ('community_member','professional_verifier') then 'approved'
          else onboarding_status
        end,
        updated_at = now()
    where id = credential_user;
  else
    insert into public.submission_review_outcomes (
      target_type, target_id, owner_id, reviewer_id,
      outcome, applicant_reason
    ) values (
      'verifier_credential', p_credential_id, credential_user, auth.uid(),
      'rejected', 'Verifier credentials were rejected after administrator review.'
    );
  end if;
  insert into public.notifications (
    user_id, event_type, event_key, title, body
  ) values (
    credential_user,
    'verifier_credentials_reviewed',
    'verifier_credentials_reviewed:' || p_credential_id::text,
    'Verifier credentials reviewed',
    case when p_approved then
      'An administrator approved your verifier credentials.'
    else
      'Your verifier credentials were rejected after administrator review. Details are available in your private review outcomes.'
    end
  )
  on conflict (user_id, event_key) where event_key is not null
  do nothing;
end;
$$;

create or replace function public.submit_verification(
  p_source_id uuid,
  p_verifier_credential_id uuid,
  p_verification_method text,
  p_sample_collected_at timestamptz,
  p_assessment_date timestamptz,
  p_laboratory_name text,
  p_limitations text,
  p_supporting_document_path text,
  p_parameters jsonb default '[]'::jsonb
) returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  verification_id uuid;
  credential_user uuid;
  credential_org uuid;
  parameter_count integer;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  perform public.consume_submission_quota('verification', 5);
  if not public.is_approved_verifier() then
    raise exception 'Approved professional verifier permission required';
  end if;
  if not public.source_accepts_submissions(p_source_id) then
    raise exception 'Water source is not eligible for verification';
  end if;
  if p_supporting_document_path is not null
     and not public.has_own_private_object(
       'verification-documents', p_supporting_document_path
     ) then
    raise exception 'Supporting document must exist in its private bucket and belong to the authenticated user';
  end if;
  if char_length(coalesce(p_verification_method,'')) > 160
     or char_length(coalesce(p_laboratory_name,'')) > 160
     or char_length(coalesce(p_limitations,'')) > 3000
     or char_length(coalesce(p_supporting_document_path,'')) > 500 then
    raise exception 'Verification fields exceed maximum length';
  end if;
  if btrim(coalesce(p_verification_method,'')) = ''
     or p_assessment_date is null
     or p_assessment_date > now() then
    raise exception 'Verification method and a non-future assessment date are required';
  end if;
  if p_parameters is null or jsonb_typeof(p_parameters) <> 'array' then
    raise exception 'Verification parameters must be a JSON array';
  end if;
  parameter_count := jsonb_array_length(p_parameters);
  if parameter_count < 1 or parameter_count > 100 then
    raise exception 'Verification parameters must contain between 1 and 100 items';
  end if;
  if p_sample_collected_at is not null
     and (p_sample_collected_at > now() or p_sample_collected_at > p_assessment_date) then
    raise exception 'Sample collection time must not be in the future or after assessment';
  end if;
  select user_id, organization_id into credential_user, credential_org
  from public.verifier_credentials
  where id = p_verifier_credential_id
    and approval_status = 'approved';
  if credential_user is null then
    raise exception 'Invalid verifier credential';
  end if;
  if credential_user <> auth.uid() then
    raise exception 'Credential does not belong to this verifier';
  end if;
  if credential_org is not null and not exists (
    select 1 from public.organizations
    where id = credential_org and approved = true
  ) then
    raise exception 'Verifier organisation is not approved';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(p_parameters) as items(value)
    where jsonb_typeof(items.value) <> 'object'
  ) then
    raise exception 'Every verification parameter must be a JSON object';
  end if;
  if exists (
    select 1
    from jsonb_array_elements(p_parameters) as items(value)
    where coalesce(jsonb_typeof(items.value->'parameter'),'') <> 'string'
       or btrim(items.value->>'parameter') = ''
       or char_length(items.value->>'parameter') > 120
       or coalesce(jsonb_typeof(items.value->'result_value'),'') <> 'string'
       or btrim(items.value->>'result_value') = ''
       or char_length(items.value->>'result_value') > 120
       or coalesce(jsonb_typeof(items.value->'units'),'') <> 'string'
       or btrim(items.value->>'units') = ''
       or char_length(items.value->>'units') > 60
       or items.value - array[
         'parameter','result_value','units','reference_standard','exceeds_reference'
       ] <> '{}'::jsonb
       or (
         items.value ? 'reference_standard'
         and jsonb_typeof(items.value->'reference_standard') not in ('string','null')
       )
       or char_length(coalesce(items.value->>'reference_standard','')) > 160
       or (
         items.value ? 'exceeds_reference'
         and jsonb_typeof(items.value->'exceeds_reference') not in ('boolean','null')
       )
  ) then
    raise exception 'Verification parameter data is invalid';
  end if;

  insert into public.verification_records (
    water_source_id, verifier_credential_id, reviewer_id,
    verification_method, sample_collected_at, assessment_date,
    laboratory_name, limitations, supporting_document_path,
    review_status
  ) values (
    p_source_id, p_verifier_credential_id, auth.uid(),
    p_verification_method, p_sample_collected_at, p_assessment_date,
    p_laboratory_name, p_limitations, p_supporting_document_path,
    'pending_review'
  ) returning id into verification_id;

  perform public.recalculate_source_verification(p_source_id);
  perform public.add_source_timeline_event(
    p_source_id, null, 'verification_requested',
    'Professional verification was submitted for independent administrative review.',
    false, auth.uid(), null, auth.uid()
  );

  insert into public.verification_parameters (
    verification_record_id, parameter, result_value, units,
    reference_standard, exceeds_reference
  )
  select
    verification_id,
    btrim(parameter_item->>'parameter'),
    nullif(btrim(parameter_item->>'result_value'),''),
    nullif(btrim(parameter_item->>'units'),''),
    nullif(btrim(parameter_item->>'reference_standard'),''),
    case
      when lower(coalesce(parameter_item->>'exceeds_reference','')) in ('true','yes','1') then true
      when lower(coalesce(parameter_item->>'exceeds_reference','')) in ('false','no','0') then false
      else null
    end
  from jsonb_array_elements(p_parameters) as items(parameter_item);

  return verification_id;
end;
$$;

create or replace function public.recalculate_source_verification(p_source_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  perform 1
  from public.water_sources
  where id = p_source_id
  for update;
  if not found then
    return;
  end if;
  update public.water_sources
  set verification_status = public.current_source_verification_status(p_source_id),
      updated_at = now()
  where id = p_source_id;
end;
$$;

create or replace function public.approve_verification(
  p_verification_id uuid,
  p_approved boolean,
  p_decision text,
  p_limitations text,
  p_retesting_recommended boolean default false
) returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  verifier_id uuid;
  verification_status text;
  credential_id uuid;
  credential_org uuid;
  source_registrant uuid;
  next_status text;
begin
  if not public.is_administrator() then
    raise exception 'Administrator permission required';
  end if;
  if p_approved is null
     or p_retesting_recommended is null
     or p_decision is null or btrim(p_decision) = ''
     or char_length(p_decision) > 2000
     or char_length(coalesce(p_limitations, '')) > 3000
     or (p_retesting_recommended and not p_approved) then
    raise exception 'Invalid verification approval decision';
  end if;
  select water_source_id, reviewer_id, review_status, verifier_credential_id
  into source_id, verifier_id, verification_status, credential_id
  from public.verification_records where id = p_verification_id
  for update;
  if source_id is null then
    raise exception 'Verification record not found';
  end if;
  if verification_status <> 'pending_review'
     or not public.source_accepts_submissions(source_id) then
    raise exception 'Verification is not eligible for approval';
  end if;
  if verifier_id = auth.uid() then
    raise exception 'Administrators cannot approve their own verification';
  end if;
  if not exists (
    select 1 from public.verification_parameters
    where verification_record_id = p_verification_id
  ) then
    raise exception 'Verification record has no parameter data';
  end if;
  select registered_by into source_registrant
  from public.water_sources
  where id = source_id;
  if source_registrant = auth.uid() then
    raise exception 'Administrators cannot approve verification for a source they registered';
  end if;
  select c.organization_id into credential_org
  from public.verifier_credentials c
  join public.user_profiles p on p.id = c.user_id
  left join public.organizations o on o.id = c.organization_id
  where c.id = credential_id
    and c.user_id = verifier_id
    and c.approval_status = 'approved'
    and p.role in (
      'professional_verifier','moderator','administrator',
      'organisation_administrator'
    )
    and p.onboarding_status = 'approved'
    and (c.organization_id is null or o.approved = true);
  if not found then
    raise exception 'Verifier credential or organisation is no longer eligible';
  end if;

  next_status := case
    when p_approved and p_retesting_recommended then 'retesting_recommended'
    when p_approved then 'approved'
    else 'rejected'
  end;

  update public.verification_records
  set review_status = next_status,
      approved_by = auth.uid(),
      verification_decision = p_decision,
      limitations = p_limitations
  where id = p_verification_id;

  perform public.recalculate_source_verification(source_id);

  perform public.add_source_timeline_event(
    source_id, null,
    case when p_approved then 'professional_verification_approved' else 'verification_rejected' end,
    case
      when p_approved then 'An independent administrator approved professional verification for this exact source.'
      else 'An independent administrator rejected this professional verification submission.'
    end,
    p_approved, auth.uid(), null, verifier_id
  );
  perform public.notify_source_subscribers(
    source_id, 'verification_reviewed',
    'verification_reviewed:' || p_verification_id::text,
    'Professional verification review completed',
    'A professional verification record for a followed source was reviewed. Check its current status and assessment date.'
  );
  insert into public.notifications (
    user_id, water_source_id, event_type, event_key, title, body
  ) values (
    verifier_id, source_id, 'verification_reviewed',
    'verification_reviewed:' || p_verification_id::text,
    'Your verification submission was reviewed',
    case when p_approved then
      'An independent administrator approved your assessment. The source page shows whether it is current or requires retesting.'
    else
      'An independent administrator did not approve your assessment.'
    end
  )
  on conflict (user_id, event_key) where event_key is not null
  do nothing;
end;
$$;

create or replace function public.mark_verification_outdated(p_verification_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  source_id uuid;
  current_status text;
begin
  if not public.is_administrator() then
    raise exception 'Administrator permission required';
  end if;
  select water_source_id, review_status into source_id, current_status
  from public.verification_records
  where id = p_verification_id
  for update;
  if source_id is null then
    raise exception 'Verification record not found';
  end if;
  if current_status not in ('approved','retesting_recommended') then
    raise exception 'Only an approved assessment can be marked outdated';
  end if;

  update public.verification_records
  set review_status = 'outdated'
  where id = p_verification_id;

  perform public.recalculate_source_verification(source_id);
  perform public.add_source_timeline_event(
    source_id, null, 'verification_outdated',
    'A prior professional assessment was marked outdated.',
    true, auth.uid(), null
  );
  perform public.notify_source_subscribers(
    source_id, 'verification_reviewed',
    'verification_outdated:' || p_verification_id::text,
    'Assessment marked outdated',
    'A prior assessment for a followed source is now historical and should not be treated as current.'
  );
end;
$$;

create or replace function public.update_basic_profile(p_display_name text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if p_display_name is not null
     and (
       char_length(btrim(p_display_name)) > 80
       or btrim(p_display_name) = ''
       or p_display_name ~ '[[:cntrl:]]'
     ) then
    raise exception 'Display name must contain 1 to 80 printable characters';
  end if;
  update public.user_profiles
  set display_name = nullif(btrim(p_display_name),''),
      updated_at = now()
  where id = auth.uid();
end;
$$;

create or replace function public.mark_notification_read(p_notification_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  update public.notifications
  set read_at = now()
  where id = p_notification_id and user_id = auth.uid();
end;
$$;

create or replace function public.get_observation_evidence_path(p_observation_id uuid)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  evidence_object_path text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if not public.is_moderator() and not exists (
    select 1
    from public.community_observations
    where id = p_observation_id
      and submitted_by = auth.uid()
  ) then
    raise exception 'Evidence access is not authorized';
  end if;
  select evidence_path into evidence_object_path
  from public.community_observations
  where id = p_observation_id;
  if not found then
    raise exception 'Observation not found';
  end if;
  return evidence_object_path;
end;
$$;

create or replace function public.get_follow_up_evidence_path(p_follow_up_id uuid)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  evidence_object_path text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if not public.is_moderator() and not exists (
    select 1
    from public.follow_ups
    where id = p_follow_up_id
      and submitted_by = auth.uid()
  ) then
    raise exception 'Evidence access is not authorized';
  end if;
  select evidence_path into evidence_object_path
  from public.follow_ups
  where id = p_follow_up_id;
  if not found then
    raise exception 'Follow-up not found';
  end if;
  return evidence_object_path;
end;
$$;

create or replace function public.get_verification_document_path(p_verification_id uuid)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  document_object_path text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if not public.is_administrator() and not exists (
    select 1
    from public.verification_records
    where id = p_verification_id
      and reviewer_id = auth.uid()
  ) then
    raise exception 'Verification document access is not authorized';
  end if;
  select supporting_document_path into document_object_path
  from public.verification_records
  where id = p_verification_id;
  if not found then
    raise exception 'Verification record not found';
  end if;
  return document_object_path;
end;
$$;

create or replace function public.get_verifier_credential_document_path(p_credential_id uuid)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
  document_object_path text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if not public.is_administrator() and not exists (
    select 1
    from public.verifier_credentials
    where id = p_credential_id
      and user_id = auth.uid()
  ) then
    raise exception 'Credential document access is not authorized';
  end if;
  select document_path into document_object_path
  from public.verifier_credentials
  where id = p_credential_id;
  if not found then
    raise exception 'Verifier credential not found';
  end if;
  return document_object_path;
end;
$$;

alter table public.user_profiles enable row level security;

alter table public.water_sources enable row level security;

alter table public.reports enable row level security;

alter table public.community_observations enable row level security;

alter table public.follow_ups enable row level security;

alter table public.organizations enable row level security;

alter table public.verifier_credentials enable row level security;

alter table public.verification_records enable row level security;

alter table public.verification_parameters enable row level security;

alter table public.source_timeline_events enable row level security;

alter table public.report_status_history enable row level security;

alter table public.moderation_records enable row level security;

alter table public.submission_review_outcomes enable row level security;

alter table public.report_subscriptions enable row level security;

alter table public.notifications enable row level security;

alter table public.submission_rate_limits enable row level security;

-- Remove every previous policy on the application tables. PostgreSQL combines
-- permissive policies with OR, so retaining an unknown legacy policy is unsafe.
do $$
declare
  existing_policy record;
begin
  for existing_policy in
    select schemaname, tablename, policyname
    from pg_policies
    where schemaname = 'public'
      and tablename = any(array[
        'user_profiles','water_sources','reports','community_observations',
        'follow_ups','organizations','verifier_credentials',
        'verification_records','verification_parameters',
        'source_timeline_events','report_status_history','moderation_records',
        'submission_review_outcomes','report_subscriptions','notifications',
        'submission_rate_limits'
      ])
  loop
    execute format(
      'drop policy %I on %I.%I',
      existing_policy.policyname,
      existing_policy.schemaname,
      existing_policy.tablename
    );
  end loop;
end;
$$;

drop policy if exists "Public read approved sources" on public.water_sources;

create policy "Public read approved sources" on public.water_sources for
select using (
        moderation_status = 'approved'
        and activity_status = 'active'
        and is_demonstration = false
    );

drop policy if exists "Users read own source registration" on public.water_sources;

create policy "Users read own source registration" on public.water_sources for
select using (
        public.is_own_source_registration (id)
    );

drop policy if exists "Staff read all sources" on public.water_sources;

create policy "Staff read all sources" on public.water_sources for
select using (public.is_moderator ());

drop policy if exists "Public read public reports" on public.reports;

create policy "Public read public reports" on public.reports for
select using (
        visibility = 'public'
        and status <> 'archived'
        and exists (
            select 1
            from public.water_sources s
            where
                s.id = water_source_id
                and s.moderation_status = 'approved'
                and s.activity_status = 'active'
                and s.is_demonstration = false
        )
    );

drop policy if exists "Users read own reports" on public.reports;

create policy "Users read own reports" on public.reports for
select using (
        auth.uid () is not null
        and public.is_own_report (id)
    );

drop policy if exists "Staff read all reports" on public.reports;

create policy "Staff read all reports" on public.reports for
select using (public.is_moderator ());

drop policy if exists "Public read approved observations" on public.community_observations;

create policy "Public read approved observations" on public.community_observations for
select using (
        moderation_status = 'approved'
        and exists (
            select 1
            from public.water_sources s
            where
                s.id = water_source_id
                and s.moderation_status = 'approved'
                and s.activity_status = 'active'
                and s.is_demonstration = false
        )
        and (
            report_id is null
            or exists (
                select 1
                from public.reports r
                where
                    r.id = report_id
                    and r.water_source_id = community_observations.water_source_id
                    and r.visibility = 'public'
                    and r.status <> 'archived'
            )
        )
    );

drop policy if exists "Users read own observations" on public.community_observations;

create policy "Users read own observations" on public.community_observations for
select using (
        auth.uid () is not null
        and public.is_own_observation (id)
    );

drop policy if exists "Staff read observations" on public.community_observations;

create policy "Staff read observations" on public.community_observations for
select using (public.is_moderator ());

drop policy if exists "Public read approved follow ups" on public.follow_ups;

create policy "Public read approved follow ups" on public.follow_ups for
select using (
        moderation_status = 'approved'
        and exists (
            select 1
            from public.water_sources s
            where
                s.id = water_source_id
                and s.moderation_status = 'approved'
                and s.activity_status = 'active'
                and s.is_demonstration = false
        )
        and (
            report_id is null
            or exists (
                select 1
                from public.reports r
                where
                    r.id = report_id
                    and r.water_source_id = follow_ups.water_source_id
                    and r.visibility = 'public'
                    and r.status <> 'archived'
            )
        )
    );

drop policy if exists "Users read own follow ups" on public.follow_ups;

create policy "Users read own follow ups" on public.follow_ups for
select using (
        auth.uid () is not null
        and public.is_own_follow_up (id)
    );

drop policy if exists "Staff read follow ups" on public.follow_ups;

create policy "Staff read follow ups" on public.follow_ups for
select using (public.is_moderator ());

drop policy if exists "Public read approved organizations" on public.organizations;

create policy "Public read approved organizations" on public.organizations for
select using (approved = true);

drop policy if exists "Administrators manage organizations" on public.organizations;

create policy "Administrators manage organizations" on public.organizations for all using (public.is_administrator ())
with
    check (public.is_administrator ());

drop policy if exists "Users read own credential" on public.verifier_credentials;

create policy "Users read own credential" on public.verifier_credentials for
select using (
        auth.uid () is not null
        and (
            public.is_own_verifier_credential (id)
            or public.is_administrator ()
        )
    );

drop policy if exists "Administrators manage credentials" on public.verifier_credentials;

create policy "Administrators read credentials" on public.verifier_credentials for
select using (public.is_administrator ());

drop policy if exists "Public read approved verification" on public.verification_records;

create policy "Public read approved verification" on public.verification_records for
select using (
        public.is_public_verification (id)
    );

drop policy if exists "Verifier read own verification" on public.verification_records;

create policy "Verifier read own verification" on public.verification_records for
select using (
        auth.uid () is not null
        and public.is_own_verification (id)
    );

drop policy if exists "Administrators read and manage verification" on public.verification_records;

create policy "Administrators read verification" on public.verification_records for
select using (public.is_administrator ());

drop policy if exists "Public read approved parameters" on public.verification_parameters;

create policy "Public read approved parameters" on public.verification_parameters for
select using (
        public.is_public_verification (verification_record_id)
    );

drop policy if exists "Administrators manage parameters" on public.verification_parameters;

create policy "Administrators read parameters" on public.verification_parameters for
select using (public.is_administrator ());

drop policy if exists "Verifiers read own parameters" on public.verification_parameters;

create policy "Verifiers read own parameters" on public.verification_parameters for
select using (
        auth.uid () is not null
        and public.is_own_verification (verification_record_id)
    );

drop policy if exists "Public read public timeline" on public.source_timeline_events;

create policy "Public read public timeline" on public.source_timeline_events for
select using (
        is_public = true
        and exists (
            select 1
            from public.water_sources s
            where
                s.id = water_source_id
                and s.moderation_status = 'approved'
                and s.activity_status = 'active'
                and s.is_demonstration = false
        )
        and (
            report_id is null
            or exists (
                select 1
                from public.reports r
                where
                    r.id = report_id
                    and r.water_source_id = source_timeline_events.water_source_id
                    and r.visibility = 'public'
                    and r.status <> 'archived'
            )
        )
    );

drop policy if exists "Staff read timeline" on public.source_timeline_events;

create policy "Staff read timeline" on public.source_timeline_events for
select using (public.is_moderator ());

drop policy if exists "Owners read own private timeline events" on public.source_timeline_events;

create policy "Owners read own private timeline events" on public.source_timeline_events for
select using (
        is_public = false
        and auth.uid () is not null
        and (
            owner_id = auth.uid ()
            or public.is_own_report (report_id)
            or (
                report_id is null
                and event_type in (
                    'source_registered', 'source_rejected'
                )
                and public.is_own_source_registration (water_source_id)
            )
        )
    );

drop policy if exists "Public read public report status" on public.report_status_history;

create policy "Public read public report status" on public.report_status_history for
select using (
        is_public = true
        and exists (
            select 1
            from public.reports r
                join public.water_sources s on s.id = r.water_source_id
            where
                r.id = report_id
                and r.visibility = 'public'
                and r.status <> 'archived'
                and s.moderation_status = 'approved'
                and s.activity_status = 'active'
                and s.is_demonstration = false
        )
    );

drop policy if exists "Staff read status history" on public.report_status_history;

create policy "Staff read status history" on public.report_status_history for
select using (public.is_moderator ());

drop policy if exists "Users read own report status history" on public.report_status_history;

create policy "Users read own report status history" on public.report_status_history for
select using (
        auth.uid () is not null
        and public.is_own_report (report_id)
    );

drop policy if exists "Staff read moderation" on public.moderation_records;

create policy "Staff read moderation" on public.moderation_records for
select using (public.is_moderator ());

drop policy if exists "Users read own private review outcomes" on public.submission_review_outcomes;

create policy "Users read own private review outcomes" on public.submission_review_outcomes for
select using (
        auth.uid () is not null
        and owner_id = auth.uid ()
    );

drop policy if exists "Staff read private review outcomes" on public.submission_review_outcomes;

create policy "Staff read private review outcomes" on public.submission_review_outcomes for
select using (
        (
            target_type <> 'verifier_credential'
            and public.is_moderator ()
        )
        or (
            target_type = 'verifier_credential'
            and public.is_administrator ()
        )
    );

create policy "Users read own subscriptions" on public.report_subscriptions for
select using (
        auth.uid () is not null
        and auth.uid () = user_id
    );

create policy "Users subscribe to eligible sources" on public.report_subscriptions for
insert
with
    check (
        auth.uid () is not null
        and auth.uid () = user_id
        and public.source_accepts_submissions (water_source_id)
    );

create policy "Users update eligible subscriptions" on public.report_subscriptions for
update using (
    auth.uid () is not null
    and auth.uid () = user_id
    and public.source_accepts_submissions (water_source_id)
)
with
    check (
        auth.uid () is not null
        and auth.uid () = user_id
        and public.source_accepts_submissions (water_source_id)
    );

create policy "Users delete own subscriptions" on public.report_subscriptions for delete using (
    auth.uid () is not null
    and auth.uid () = user_id
);

drop policy if exists "Users read own notifications" on public.notifications;

create policy "Users read own notifications" on public.notifications for
select using (
        auth.uid () is not null
        and auth.uid () = user_id
    );

drop policy if exists "Users read own profile" on public.user_profiles;

create policy "Users read own profile" on public.user_profiles for
select using (
        auth.uid () is not null
        and auth.uid () = id
    );

-- Supabase Storage: objects stay private, and legacy permissive policies cannot
-- grant access to any of these four AquaVanguard buckets.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values
  ('community-observation-evidence', 'community-observation-evidence', false, 10485760,
   array['image/jpeg','image/png','image/webp','application/pdf']),
  ('follow-up-evidence', 'follow-up-evidence', false, 10485760,
   array['image/jpeg','image/png','image/webp','application/pdf']),
  ('verification-documents', 'verification-documents', false, 10485760,
   array['image/jpeg','image/png','image/webp','application/pdf']),
  ('verifier-credential-documents', 'verifier-credential-documents', false, 10485760,
   array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do nothing;

do $$
begin
  if exists (
    select 1 from storage.buckets
    where id in (
      'community-observation-evidence','follow-up-evidence',
      'verification-documents','verifier-credential-documents'
    )
      and (
        public = true
        or file_size_limit is null
        or file_size_limit > 10485760
        or allowed_mime_types is null
        or not (
          allowed_mime_types @> array[
            'image/jpeg','image/png','image/webp','application/pdf'
          ]
          and array[
            'image/jpeg','image/png','image/webp','application/pdf'
          ] @> allowed_mime_types
        )
      )
  ) then
    raise exception 'AquaVanguard evidence buckets must be private and use the migration MIME and size limits before rerunning';
  end if;
end;
$$;

drop policy if exists "AquaVanguard private evidence read" on storage.objects;
drop policy if exists "AquaVanguard private evidence upload" on storage.objects;
drop policy if exists "AquaVanguard evidence select guard" on storage.objects;
drop policy if exists "AquaVanguard evidence insert guard" on storage.objects;
drop policy if exists "AquaVanguard evidence update guard" on storage.objects;
drop policy if exists "AquaVanguard evidence delete guard" on storage.objects;

create policy "AquaVanguard private evidence read"
  on storage.objects for select to authenticated
  using (
    bucket_id in (
      'community-observation-evidence','follow-up-evidence',
      'verification-documents','verifier-credential-documents'
    )
    and (
      public.is_own_storage_path(name)
      or (
        bucket_id in ('community-observation-evidence','follow-up-evidence')
        and public.is_moderator()
      )
      or (
        bucket_id in ('verification-documents','verifier-credential-documents')
        and public.is_administrator()
      )
    )
  );

create policy "AquaVanguard private evidence upload"
  on storage.objects for insert to authenticated
  with check (
    bucket_id in (
      'community-observation-evidence','follow-up-evidence',
      'verification-documents','verifier-credential-documents'
    )
    and public.is_own_storage_path(name)
    and (
      bucket_id <> 'verification-documents'
      or public.is_approved_verifier()
    )
  );

create policy "AquaVanguard evidence select guard"
  on storage.objects as restrictive for select to public
  using (
    bucket_id not in (
      'community-observation-evidence','follow-up-evidence',
      'verification-documents','verifier-credential-documents'
    )
    or (
      auth.uid() is not null
      and (
        public.is_own_storage_path(name)
        or (
          bucket_id in ('community-observation-evidence','follow-up-evidence')
          and public.is_moderator()
        )
        or (
          bucket_id in ('verification-documents','verifier-credential-documents')
          and public.is_administrator()
        )
      )
    )
  );

create policy "AquaVanguard evidence insert guard"
  on storage.objects as restrictive for insert to public
  with check (
    bucket_id not in (
      'community-observation-evidence','follow-up-evidence',
      'verification-documents','verifier-credential-documents'
    )
    or (
      auth.uid() is not null
      and public.is_own_storage_path(name)
      and (
        bucket_id <> 'verification-documents'
        or public.is_approved_verifier()
      )
    )
  );

create policy "AquaVanguard evidence update guard"
  on storage.objects as restrictive for update to public
  using (
    bucket_id not in (
      'community-observation-evidence','follow-up-evidence',
      'verification-documents','verifier-credential-documents'
    )
  )
  with check (
    bucket_id not in (
      'community-observation-evidence','follow-up-evidence',
      'verification-documents','verifier-credential-documents'
    )
  );

create policy "AquaVanguard evidence delete guard"
  on storage.objects as restrictive for delete to public
  using (
    bucket_id not in (
      'community-observation-evidence','follow-up-evidence',
      'verification-documents','verifier-credential-documents'
    )
  );

grant select, insert on storage.objects to authenticated;

-- Rebuild the public-facing directory view so an older wider projection
-- cannot retain columns removed from the current privacy model. No CASCADE:
-- unexpected dependent views must be reviewed rather than silently removed.
drop view if exists public.water_source_directory;

create view public.water_source_directory
with (security_invoker = true) as
select
    s.id,
    s.public_id,
    s.name,
    s.source_type,
    s.state,
    s.lga,
    s.community,
    s.approximate_lat,
    s.approximate_lng,
    s.preliminary_risk,
    s.risk_reasons,
    public.current_source_verification_status (s.id) as verification_status,
    s.activity_status,
    s.is_demonstration,
    s.created_at,
    s.updated_at,
    (
        select count(*)
        from public.reports r
        where
            r.water_source_id = s.id
            and r.visibility = 'public'
            and r.status <> 'archived'
    ) as report_count,
    (
        select count(*)
        from public.community_observations o
        where
            o.water_source_id = s.id
            and o.moderation_status = 'approved'
            and (
                o.report_id is null
                or exists (
                    select 1
                    from public.reports r
                    where
                        r.id = o.report_id
                        and r.visibility = 'public'
                        and r.status <> 'archived'
                )
            )
    ) as observation_count
from public.water_sources s;

-- A legacy view can bypass base-table RLS when owned by a privileged role.
-- Revoke API access to every dependent view/materialized view; the safe
-- directory view is granted explicitly below after this cleanup.
do $$
declare
  dependent_view record;
begin
  for dependent_view in
    select distinct view_schema.nspname as schema_name,
           view_relation.relname as view_name
    from pg_rewrite rewrite_rule
    join pg_class view_relation on view_relation.oid = rewrite_rule.ev_class
    join pg_namespace view_schema on view_schema.oid = view_relation.relnamespace
    join pg_depend dependency
      on dependency.classid = 'pg_rewrite'::regclass
     and dependency.objid = rewrite_rule.oid
     and dependency.refclassid = 'pg_class'::regclass
    join pg_class referenced_relation on referenced_relation.oid = dependency.refobjid
    join pg_namespace referenced_schema
      on referenced_schema.oid = referenced_relation.relnamespace
    where view_schema.nspname = 'public'
      and view_relation.relkind in ('v','m')
      and referenced_schema.nspname = 'public'
      and referenced_relation.relname = any(array[
        'user_profiles','water_sources','reports','community_observations',
        'follow_ups','organizations','verifier_credentials',
        'verification_records','verification_parameters',
        'source_timeline_events','report_status_history','moderation_records',
        'submission_review_outcomes','report_subscriptions','notifications',
        'submission_rate_limits'
      ])
  loop
    execute format(
      'revoke all on %I.%I from public, anon, authenticated',
      dependent_view.schema_name,
      dependent_view.view_name
    );
  end loop;
end;
$$;

-- Direct table writes are not exposed as API operations. The RPC functions above
-- perform validated writes through security-definer functions.
revoke all on public.user_profiles,
public.water_sources,
public.reports,
public.community_observations,
public.follow_ups,
public.organizations,
public.verifier_credentials,
public.verification_records,
public.verification_parameters,
public.source_timeline_events,
public.report_status_history,
public.moderation_records,
public.submission_review_outcomes,
public.report_subscriptions,
public.notifications,
public.submission_rate_limits
from public, anon, authenticated;

revoke all on sequence public.water_source_id_seq,
public.report_public_id_seq
from public, anon, authenticated;

do $$
declare
  private_column record;
begin
  for private_column in
    select * from (values
      ('water_sources','verification_status'),
      ('water_sources','registered_by'),
      ('reports','reporter_id'),
      ('reports','idempotency_key'),
      ('reports','is_anonymous'),
      ('community_observations','submitted_by'),
      ('community_observations','evidence_path'),
      ('community_observations','is_anonymous'),
      ('follow_ups','submitted_by'),
      ('follow_ups','evidence_path'),
      ('follow_ups','is_anonymous'),
      ('verifier_credentials','user_id'),
      ('verifier_credentials','document_path'),
      ('verifier_credentials','approved_by'),
      ('verification_records','verifier_credential_id'),
      ('verification_records','reviewer_id'),
      ('verification_records','approved_by'),
      ('verification_records','supporting_document_path'),
      ('source_timeline_events','actor_id'),
      ('source_timeline_events','owner_id'),
      ('report_status_history','actor_id'),
      ('report_status_history','explanation'),
      ('moderation_records','moderator_id'),
      ('moderation_records','reason')
    ) as columns_to_revoke(table_name, column_name)
  loop
    if exists (
      select 1
      from pg_attribute
      where attrelid = format('public.%I', private_column.table_name)::regclass
        and attname = private_column.column_name
        and not attisdropped
    ) then
      execute format(
        'revoke select (%I) on public.%I from public, anon, authenticated',
        private_column.column_name,
        private_column.table_name
      );
    end if;
  end loop;
end;
$$;

revoke
insert
,
update,
delete on public.user_profiles
from anon, authenticated;

revoke
insert
,
update,
delete on public.water_sources
from anon, authenticated;

revoke
select on public.water_sources
from public, anon, authenticated;

revoke
insert
,
update,
delete,
select on public.reports
from public, anon, authenticated;

revoke
insert
,
update,
delete on public.community_observations
from anon, authenticated;

revoke
insert
,
update,
delete on public.follow_ups
from anon, authenticated;

revoke
insert
,
update,
delete on public.organizations
from anon, authenticated;

revoke
insert
,
update,
delete on public.verifier_credentials
from anon, authenticated;

revoke
insert
,
update,
delete on public.verification_records
from anon, authenticated;

revoke
insert
,
update,
delete on public.verification_parameters
from anon, authenticated;

revoke
insert
,
update,
delete on public.source_timeline_events
from anon, authenticated;

revoke
insert
,
update,
delete on public.report_status_history
from anon, authenticated;

revoke
insert
,
update,
delete on public.moderation_records
from anon, authenticated;

revoke
insert
,
update,
delete on public.submission_review_outcomes
from anon, authenticated;

revoke
insert
,
update,
delete on public.notifications
from anon, authenticated;

revoke
insert
,
update,
delete,
select on public.submission_rate_limits
from anon, authenticated;

revoke
select on public.community_observations, public.follow_ups, public.verification_records, public.verifier_credentials, public.source_timeline_events, public.report_status_history
from public, anon, authenticated;

revoke
select (
        verification_status, registered_by
    ) on public.water_sources
from public, anon, authenticated;

revoke
select (reporter_id, idempotency_key) on public.reports
from public, anon, authenticated;

revoke
select (evidence_path) on public.community_observations
from public, anon, authenticated;

revoke
select (evidence_path) on public.follow_ups
from public, anon, authenticated;

revoke
select (supporting_document_path) on public.verification_records
from public, anon, authenticated;

revoke
select (document_path) on public.verifier_credentials
from public, anon, authenticated;

grant
select (
        id, public_id, name, source_type, state, lga, community, approximate_lat, approximate_lng, preliminary_risk, risk_reasons, moderation_status, activity_status, is_demonstration, created_at, updated_at
    ) on public.water_sources to anon, authenticated;

grant
select (
        id, public_id, water_source_id, title, observations, preliminary_risk, risk_reasons, status, visibility, created_at, updated_at
    ) on public.reports to anon, authenticated;

grant
select (
        id, water_source_id, report_id, observations, observation_type, moderation_status, created_at
    ) on public.community_observations to anon, authenticated;

grant
select (
        id, water_source_id, report_id, parameter, measurement_value, units, testing_method, moderation_status, recorded_at
    ) on public.follow_ups to anon, authenticated;

grant
select (
        id, water_source_id, verification_method, sample_collected_at, assessment_date, laboratory_name, limitations, review_status, verification_decision, created_at
    ) on public.verification_records to anon, authenticated;

grant
select (
        id, organization_id, verifier_name, professional_role, credentials, approval_status, approved_at, created_at
    ) on public.verifier_credentials to authenticated;

grant
select (user_id, approved_by) on public.verifier_credentials to authenticated;

grant
select (
        id, water_source_id, report_id, event_type, description, organization_id, is_public, occurred_at
    ) on public.source_timeline_events to anon, authenticated;

grant
select (
        id, report_id, previous_status, new_status, is_public, created_at
    ) on public.report_status_history to anon, authenticated;

grant select on public.moderation_records to authenticated;

grant select on public.submission_review_outcomes to authenticated;

-- Normalize owners and revoke API access for any legacy SECURITY DEFINER
-- function that references an AquaVanguard table. Only audited RPCs are re-granted.
do $$
declare
  legacy_function record;
begin
  for legacy_function in
    select p.oid::regprocedure as signature
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.prokind = 'f'
      and p.prosecdef
      and (
        p.proname = 'has_own_private_object'
        or pg_get_functiondef(p.oid) ~* (
          'user_profiles|water_sources|reports|community_observations|follow_ups|' ||
          'organizations|verifier_credentials|verification_records|' ||
          'verification_parameters|source_timeline_events|report_status_history|' ||
          'moderation_records|submission_review_outcomes|report_subscriptions|' ||
          'notifications|submission_rate_limits'
        )
      )
  loop
    execute format(
      'alter function %s owner to postgres',
      legacy_function.signature
    );
    execute format(
      'revoke execute on function %s from public, anon, authenticated',
      legacy_function.signature
    );
  end loop;
end;
$$;

revoke
execute on function public.is_administrator ()
from public, anon, authenticated;

revoke
execute on function public.is_moderator ()
from public, anon, authenticated;

revoke
execute on function public.is_approved_verifier ()
from public, anon, authenticated;

revoke
execute on function public.is_approved_verifier_credential (uuid)
from public, anon, authenticated;

revoke
execute on function public.is_public_verification (uuid)
from public, anon, authenticated;

revoke
execute on function public.is_own_source_registration (uuid)
from public, anon, authenticated;

revoke
execute on function public.is_own_report (uuid)
from public, anon, authenticated;

revoke
execute on function public.is_own_observation (uuid)
from public, anon, authenticated;

revoke
execute on function public.is_own_follow_up (uuid)
from public, anon, authenticated;

revoke
execute on function public.is_own_verification (uuid)
from public, anon, authenticated;

revoke
execute on function public.is_own_verifier_credential (uuid)
from public, anon, authenticated;

revoke
execute on function public.is_own_storage_path (text)
from public, anon, authenticated;

revoke
execute on function public.has_own_private_object (text, text)
from public, anon, authenticated;

revoke
execute on function public.current_source_verification_status (uuid)
from public, anon, authenticated;

revoke
execute on function public.consume_submission_quota (text, integer)
from public, anon, authenticated;

revoke
execute on function public.consume_subscription_quota_trigger ()
from public, anon, authenticated;

revoke
execute on function public.source_accepts_submissions (uuid)
from public, anon, authenticated;

revoke
execute on function public.community_source_accepts_submissions (uuid)
from public, anon, authenticated;

revoke
execute on function public.handle_new_user ()
from public, anon, authenticated;

revoke
execute on function public.set_updated_at ()
from public, anon, authenticated;

revoke execute on function public.classify_preliminary_risk(text[]) from public, anon, authenticated;

revoke
execute on function public.recalculate_source_risk (uuid)
from public, anon, authenticated;

revoke
execute on function public.add_source_timeline_event (
    uuid,
    uuid,
    text,
    text,
    boolean,
    uuid,
    uuid
)
from public, anon, authenticated;

revoke
execute on function public.add_source_timeline_event (
    uuid,
    uuid,
    text,
    text,
    boolean,
    uuid,
    uuid,
    uuid
)
from public, anon, authenticated;

revoke
execute on function public.notify_source_subscribers (
    uuid,
    text,
    text,
    text,
    text,
    uuid
)
from public, anon, authenticated;

revoke
execute on function public.register_water_source (
    text,
    text,
    text,
    text,
    text,
    numeric,
    numeric
)
from public, anon, authenticated;

revoke execute on function public.submit_report(uuid,text,text,text[],text,text) from public, anon, authenticated;

revoke
execute on function public.submit_community_observation (uuid, uuid, text, text, text)
from public, anon, authenticated;

revoke
execute on function public.submit_follow_up (
    uuid,
    uuid,
    text,
    text,
    text,
    text,
    text
)
from public, anon, authenticated;

revoke
execute on function public.approve_community_observation (uuid)
from public, anon, authenticated;

revoke
execute on function public.approve_follow_up (uuid)
from public, anon, authenticated;

revoke
execute on function public.approve_report (uuid)
from public, anon, authenticated;

revoke
execute on function public.reject_report (uuid, text)
from public, anon, authenticated;

revoke execute on function public.correct_report(uuid,text[],text) from public, anon, authenticated;

revoke
execute on function public.archive_report (uuid, text)
from public, anon, authenticated;

revoke
execute on function public.approve_water_source (uuid)
from public, anon, authenticated;

revoke
execute on function public.reject_water_source (uuid, text)
from public, anon, authenticated;

revoke
execute on function public.reject_community_observation (uuid, text)
from public, anon, authenticated;

revoke
execute on function public.reject_follow_up (uuid, text)
from public, anon, authenticated;

revoke
execute on function public.submit_verifier_credentials (text, text, text, text, uuid)
from public, anon, authenticated;

revoke
execute on function public.approve_verifier_credentials (uuid, boolean, text)
from public, anon, authenticated;

revoke
execute on function public.submit_verification (
    uuid,
    uuid,
    text,
    timestamptz,
    timestamptz,
    text,
    text,
    text,
    jsonb
)
from public, anon, authenticated;

revoke
execute on function public.recalculate_source_verification (uuid)
from public, anon, authenticated;

revoke
execute on function public.approve_verification (
    uuid,
    boolean,
    text,
    text,
    boolean
)
from public, anon, authenticated;

revoke
execute on function public.mark_verification_outdated (uuid)
from public, anon, authenticated;

revoke
execute on function public.update_basic_profile (text)
from public, anon, authenticated;

revoke
execute on function public.mark_notification_read (uuid)
from public, anon, authenticated;

revoke
execute on function public.get_observation_evidence_path (uuid)
from public, anon, authenticated;

revoke
execute on function public.get_follow_up_evidence_path (uuid)
from public, anon, authenticated;

revoke
execute on function public.get_verification_document_path (uuid)
from public, anon, authenticated;

revoke
execute on function public.get_verifier_credential_document_path (uuid)
from public, anon, authenticated;

grant
execute on function public.is_administrator () to anon,
authenticated;

grant
execute on function public.is_moderator () to anon,
authenticated;

grant
execute on function public.is_approved_verifier () to authenticated;

grant
execute on function public.is_public_verification (uuid) to anon,
authenticated;

grant
execute on function public.is_own_source_registration (uuid) to anon,
authenticated;

grant
execute on function public.is_own_report (uuid) to anon,
authenticated;

grant
execute on function public.is_own_observation (uuid) to anon,
authenticated;

grant
execute on function public.is_own_follow_up (uuid) to authenticated;

grant
execute on function public.is_own_verification (uuid) to authenticated;

grant
execute on function public.is_own_verifier_credential (uuid) to authenticated;

grant
execute on function public.is_own_storage_path (text) to authenticated;

grant
execute on function public.current_source_verification_status (uuid) to anon,
authenticated;

grant
execute on function public.register_water_source (
    text,
    text,
    text,
    text,
    text,
    numeric,
    numeric
) to authenticated;

grant execute on function public.submit_report(uuid,text,text,text[],text,text) to authenticated;

grant
execute on function public.submit_community_observation (uuid, uuid, text, text, text) to authenticated;

grant
execute on function public.submit_follow_up (
    uuid,
    uuid,
    text,
    text,
    text,
    text,
    text
) to authenticated;

grant
execute on function public.approve_community_observation (uuid) to authenticated;

grant
execute on function public.approve_follow_up (uuid) to authenticated;

grant
execute on function public.approve_report (uuid) to authenticated;

grant
execute on function public.reject_report (uuid, text) to authenticated;

grant execute on function public.correct_report(uuid,text[],text) to authenticated;

grant
execute on function public.archive_report (uuid, text) to authenticated;

grant
execute on function public.approve_water_source (uuid) to authenticated;

grant
execute on function public.reject_water_source (uuid, text) to authenticated;

grant
execute on function public.reject_community_observation (uuid, text) to authenticated;

grant
execute on function public.reject_follow_up (uuid, text) to authenticated;

grant
execute on function public.submit_verifier_credentials (text, text, text, text, uuid) to authenticated;

grant
execute on function public.approve_verifier_credentials (uuid, boolean, text) to authenticated;

grant
execute on function public.submit_verification (
    uuid,
    uuid,
    text,
    timestamptz,
    timestamptz,
    text,
    text,
    text,
    jsonb
) to authenticated;

grant
execute on function public.approve_verification (
    uuid,
    boolean,
    text,
    text,
    boolean
) to authenticated;

grant
execute on function public.mark_verification_outdated (uuid) to authenticated;

grant
execute on function public.update_basic_profile (text) to authenticated;

grant
execute on function public.mark_notification_read (uuid) to authenticated;

grant
execute on function public.get_observation_evidence_path (uuid) to authenticated;

grant
execute on function public.get_follow_up_evidence_path (uuid) to authenticated;

grant
execute on function public.get_verification_document_path (uuid) to authenticated;

grant
execute on function public.get_verifier_credential_document_path (uuid) to authenticated;

grant usage on schema public to anon, authenticated;

grant
select
    on public.water_source_directory,
    public.organizations,
    public.verification_parameters,
    public.user_profiles,
    public.report_subscriptions,
    public.notifications to anon,
    authenticated;

grant
insert
,
    delete on public.report_subscriptions to authenticated;

revoke
update (
    water_source_id,
    user_id,
    notifications_enabled,
    created_at
) on public.report_subscriptions
from public, anon, authenticated;

grant
update (notifications_enabled) on public.report_subscriptions to authenticated;

grant insert , update on public.organizations to authenticated;

grant
execute on function public.source_accepts_submissions (uuid) to authenticated;

-- Initial administrator bootstrap is intentionally not automated:
-- 1. Create and confirm the intended account through Supabase Auth.
-- 2. Copy that auth.users UUID.
-- 3. In the Supabase SQL Editor, run only once:
--    update public.user_profiles
--    set role = 'administrator', onboarding_status = 'approved'
--    where id = '<confirmed-auth-user-uuid>';
-- 4. Verify that the profile row is approved before granting administrator access.
-- Never accept a user-selected role or credential as administrator approval.