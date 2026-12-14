-- TrackApp: Supabase schema (no data).
-- Run once in the SQL editor of a new Supabase project, then add your Auth user to
-- public.app_owner (see the end of this file). The app signs in with that user;
-- an LLM or any server-side client uses the service role, which bypasses RLS.
-- Day boundaries in the views use 'Europe/Madrid': replace it with your time zone.

create schema if not exists private;

-- Owner ------------------------------------------------------------------------

create table public.app_owner (
  uid uuid primary key references auth.users (id) on delete cascade,
  created_at timestamptz not null default now()
);
comment on table public.app_owner is 'Auth users allowed to read and write. Usually one.';
alter table public.app_owner enable row level security;

create or replace function private.is_owner() returns boolean
language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.app_owner where uid = (select auth.uid())) $$;
grant usage on schema private to authenticated;
grant execute on function private.is_owner() to authenticated;

-- Tables -----------------------------------------------------------------------

create table public.profile (
  id smallint primary key default 1 check (id = 1),
  height_cm numeric(5,1),
  goal_kcal int,
  goal_protein_g int,
  goal_body_fat_pct numeric(4,1),
  goal_weight_kg numeric(5,2),
  goal_date date,
  notes text,
  updated_at timestamptz not null default now()
);
comment on table public.profile is 'Current profile and goals. One row.';

create table public.health_samples (
  id uuid primary key default gen_random_uuid(),
  metric text not null,
  value numeric not null,
  unit text not null,
  start_at timestamptz not null,
  end_at timestamptz,
  source text not null default 'manual',
  healthkit_uuid text,
  created_at timestamptz not null default now()
);
comment on table public.health_samples is 'One row per measurement. metric: weight, body_fat, waist, steps, active_kcal, resting_kcal, resting_hr, hrv_sdnn, sleep_minutes… source: healthkit, trackapp, manual, lab.';
create unique index health_samples_hk on public.health_samples (healthkit_uuid) where healthkit_uuid is not null;
create index health_samples_metric_time on public.health_samples (metric, start_at desc);

create table public.food_logs (
  id uuid primary key default gen_random_uuid(),
  logged_at timestamptz not null,
  description text not null,
  kcal int not null,
  protein_g numeric(6,1) not null default 0,
  carbs_g numeric(6,1) not null default 0,
  fat_g numeric(6,1) not null default 0,
  fiber_g numeric(6,1) not null default 0,
  source text,
  breakdown jsonb,
  contains_dairy boolean generated always as (description ilike '%(lácteo)%') stored,
  origin text not null default 'app',
  created_at timestamptz not null default now()
);
comment on table public.food_logs is 'Meals logged in TrackApp. contains_dairy comes from the "(lácteo)" mark in the description.';
create index food_logs_time on public.food_logs (logged_at desc);

create table public.saved_foods (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  kind text not null default 'meal' check (kind in ('meal','supplement')),
  kcal integer not null,
  protein_g numeric not null default 0,
  carbs_g numeric not null default 0,
  fat_g numeric not null default 0,
  fiber_g numeric not null default 0,
  breakdown jsonb,
  portions jsonb,
  brand text not null default '',
  store text not null default '',
  product_url text not null default '',
  image_url text not null default '',
  ingredients text not null default '',
  package_g integer not null default 0,
  max_per_day_g integer not null default 0,
  steps text not null default '',
  is_staple boolean not null default false,
  is_quick_action boolean not null default false,
  times_used integer not null default 0,
  last_used_at timestamptz,
  slot text not null default '',
  suggested_time text not null default '',
  prep_night boolean not null default false,
  photo_path text not null default '',
  origin text not null default 'app',
  created_at timestamptz not null default now()
);
comment on table public.saved_foods is 'Saved foods (products, recipes, supplements). Recipes have non-empty steps. portions: [{id, name, grams}].';

create table public.supplements (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  dose text,
  time_of_day text,
  cadence text,
  purpose text,
  note text,
  active boolean not null default true,
  started_on date,
  stopped_on date,
  sort_order int not null default 0,
  origin text not null default 'app',
  created_at timestamptz not null default now()
);

create table public.supplement_intakes (
  id uuid primary key default gen_random_uuid(),
  supplement_id uuid not null references public.supplements (id) on delete cascade,
  taken_at timestamptz not null default now(),
  day date not null,
  units smallint check (units is null or units >= 0),
  origin text not null default 'app',
  created_at timestamptz not null default now()
);
create index supplement_intakes_sup_day on public.supplement_intakes (supplement_id, day desc);

create table public.medications (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  active_ingredient text,
  condition text,
  dose text,
  schedule text,
  prescribed_by text,
  started_on date,
  stopped_on date,
  note text,
  healthkit_id text unique,
  created_at timestamptz not null default now()
);

create table public.medication_doses (
  id uuid primary key default gen_random_uuid(),
  medication_id uuid not null references public.medications (id) on delete cascade,
  taken_at timestamptz not null,
  amount numeric,
  unit text,
  status text not null default 'taken' check (status in ('taken', 'skipped')),
  source text not null default 'manual',
  healthkit_uuid text,
  created_at timestamptz not null default now()
);
create unique index medication_doses_hk on public.medication_doses (healthkit_uuid) where healthkit_uuid is not null;
create index medication_doses_med_time on public.medication_doses (medication_id, taken_at desc);

create table public.skin_routine_steps (
  id uuid primary key default gen_random_uuid(),
  zone text not null default 'face',
  time_of_day text not null default 'am',
  sort_order int not null default 0,
  step_name text not null,
  product text,
  active_ingredient text,
  cadence text not null default 'daily',
  spot_only boolean not null default false,
  enabled boolean not null default true,
  note text,
  options jsonb,
  origin text not null default 'app',
  created_at timestamptz not null default now()
);

create table public.skin_day_logs (
  id uuid primary key default gen_random_uuid(),
  day date not null unique,
  tone int,
  oiliness smallint check (oiliness between 1 and 5),
  irritation smallint check (irritation between 1 and 5),
  active_lesions int,
  am_done boolean not null default false,
  pm_done boolean not null default false,
  sunscreen_applied boolean not null default false,
  sunscreen_reapplied int not null default 0,
  applied jsonb,
  notes text,
  origin text not null default 'app',
  created_at timestamptz not null default now()
);

create table public.exercises (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  aliases text[] not null default '{}',
  kind text,
  equipment text,
  muscles jsonb,
  is_compound boolean,
  notes text,
  origin text not null default 'app',
  created_at timestamptz not null default now()
);

create table public.workouts (
  id uuid primary key default gen_random_uuid(),
  started_at timestamptz not null,
  name text not null,
  kind text,
  duration_min int,
  intensity text,
  areas text[] not null default '{}',
  notes text,
  healthkit_id text unique,
  active_kcal int,
  avg_hr int,
  max_hr int,
  watch_activity text,
  class_results jsonb,
  origin text not null default 'app',
  created_at timestamptz not null default now()
);
create index workouts_time on public.workouts (started_at desc);

create table public.workout_sets (
  id uuid primary key default gen_random_uuid(),
  workout_id uuid not null references public.workouts (id) on delete cascade,
  exercise_id uuid references public.exercises (id) on delete set null,
  exercise_name text not null,
  set_order int not null,
  weight_kg numeric(6,2),
  reps int,
  hold_seconds int,
  rir int,
  is_warmup boolean not null default false,
  tempo text,
  superset_group text,
  rest_seconds int,
  set_style text,
  eccentric_mode text,
  planned_rest_seconds integer,
  origin text not null default 'app',
  created_at timestamptz not null default now()
);
create index workout_sets_workout on public.workout_sets (workout_id, set_order);
create index workout_sets_exercise on public.workout_sets (exercise_id);

create table public.lab_panels (
  id uuid primary key default gen_random_uuid(),
  taken_on date not null,
  source text not null,
  fasting boolean,
  weight_kg numeric(5,2),
  height_cm numeric(5,1),
  waist_cm numeric(5,1),
  systolic int,
  diastolic int,
  resting_hr int,
  note text,
  origin text not null default 'app',
  created_at timestamptz not null default now()
);

create table public.lab_results (
  id uuid primary key default gen_random_uuid(),
  panel_id uuid not null references public.lab_panels (id) on delete cascade,
  marker text not null,
  value numeric not null,
  unit text,
  ref_low numeric,
  ref_high numeric,
  note text,
  origin text not null default 'app',
  unique (panel_id, marker)
);

create table public.health_events (
  id uuid primary key default gen_random_uuid(),
  occurred_on date not null,
  date_precision text not null default 'day' check (date_precision in ('day', 'month', 'year')),
  kind text not null check (kind in ('diagnostico', 'cita', 'procedimiento', 'tratamiento', 'sintoma', 'prueba', 'nota')),
  title text not null,
  detail text,
  specialist text,
  created_at timestamptz not null default now()
);
create index health_events_time on public.health_events (occurred_on desc);

create table public.sleep_nights (
  id uuid primary key,
  day date not null unique,
  bedtime timestamptz not null,
  sleep_onset timestamptz not null,
  wake_time timestamptz not null,
  asleep_min integer not null,
  rem_min integer not null default 0,
  core_min integer not null default 0,
  deep_min integer not null default 0,
  awake_min integer,
  awakenings integer,
  latency_min integer not null default 0,
  nap_min integer not null default 0,
  has_stages boolean not null default false,
  source text not null,
  score integer not null,
  score_duration integer not null,
  score_schedule integer,
  score_interruptions integer,
  hrv_ms numeric,
  hrv_rmssd_ms numeric,
  heart_rate_avg numeric,
  heart_rate_min numeric,
  respiratory_rate numeric,
  wrist_temp_c numeric,
  spo2_pct numeric,
  breathing_disturbances numeric,
  stages jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);
comment on table public.sleep_nights is 'One night per wake-up day, computed by the app from Health sleep stages. Upload only.';

-- Two-way sync -------------------------------------------------------------------
-- Rows written without a user session (an LLM, the service role) get origin = 'claude'
-- so the app pulls them. Deletions without a session are queued in deleted_rows.

create table public.deleted_rows (
  table_name text not null,
  row_id uuid not null,
  deleted_at timestamptz not null default now(),
  primary key (table_name, row_id)
);

create or replace function private.stamp_origin() returns trigger
language plpgsql set search_path = '' as $$
begin
  new.origin := case when auth.uid() is null then 'claude' else 'app' end;
  return new;
end $$;

create or replace function private.log_delete() returns trigger
language plpgsql set search_path = '' as $$
begin
  if auth.uid() is null then
    insert into public.deleted_rows (table_name, row_id) values (tg_table_name, old.id)
    on conflict do nothing;
  end if;
  return old;
end $$;

do $$
declare t text;
begin
  foreach t in array array['food_logs','saved_foods','supplements','supplement_intakes','skin_routine_steps',
    'skin_day_logs','exercises','workouts','workout_sets','lab_panels','lab_results'] loop
    execute format('create index %I on public.%I (id) where origin = ''claude''', t || '_origin_claude', t);
    execute format('create trigger %I before insert or update on public.%I for each row execute function private.stamp_origin()', t || '_origin', t);
    execute format('create trigger %I after delete on public.%I for each row execute function private.log_delete()', t || '_deleted', t);
  end loop;
end $$;

-- Trash: every deleted row is kept for 30 days -----------------------------------

create table public.trash (
  id bigint generated always as identity primary key,
  table_name text not null,
  row_id text,
  row_data jsonb not null,
  deleted_by text not null check (deleted_by in ('app', 'claude')),
  deleted_at timestamptz not null default now()
);
comment on table public.trash is 'Rows deleted in the last 30 days. Restore with select public.restore_deleted(id).';
create index trash_deleted_at_idx on public.trash (deleted_at);
create index trash_table_row_idx on public.trash (table_name, row_id);

create function private.keep_deleted() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.trash (table_name, row_id, row_data, deleted_by)
  values (tg_table_name, to_jsonb(old) ->> 'id', to_jsonb(old),
          case when auth.uid() is null then 'claude' else 'app' end);
  return old;
end $$;

create function private.purge_trash() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.trash where deleted_at < now() - interval '30 days';
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['food_logs','saved_foods','supplements','supplement_intakes','medications',
    'medication_doses','skin_routine_steps','skin_day_logs','exercises','workouts','workout_sets',
    'lab_panels','lab_results','health_events','health_samples','profile','sleep_nights'] loop
    execute format('create trigger %I before delete on public.%I for each row execute function private.keep_deleted()', t || '_trash', t);
    execute format('create trigger %I after delete on public.%I for each statement execute function private.purge_trash()', t || '_trash_purge', t);
  end loop;
end $$;

-- Restores parents first (workouts before workout_sets, lab_panels before lab_results).
create function public.restore_deleted(p_trash_id bigint) returns text
language plpgsql set search_path = '' as $$
declare
  t public.trash;
  cols text;
begin
  select * into t from public.trash where id = p_trash_id;
  if not found then
    raise exception 'No row % in trash', p_trash_id;
  end if;
  select string_agg(quote_ident(a.attname), ', ' order by a.attnum) into cols
  from pg_attribute a
  where a.attrelid = format('public.%I', t.table_name)::regclass
    and a.attnum > 0 and not a.attisdropped and a.attgenerated = '';
  execute format('insert into public.%I (%s) select %s from jsonb_populate_record(null::public.%I, $1)',
                 t.table_name, cols, cols, t.table_name)
    using t.row_data;
  delete from public.deleted_rows where table_name = t.table_name and row_id::text = t.row_id;
  delete from public.trash where id = p_trash_id;
  return format('%s %s restored', t.table_name, t.row_id);
end $$;
revoke execute on function public.restore_deleted(bigint) from public, anon, authenticated;

-- log_meal: log a meal in one call with the exact format the app expects ----------

create function public.log_meal(
  p_description text,
  p_items jsonb,
  p_logged_at timestamptz default now(),
  p_source text default 'text',
  p_dairy boolean default false
) returns public.food_logs
language plpgsql set search_path = '' as $$
declare
  item jsonb;
  breakdown jsonb := '[]'::jsonb;
  description text := btrim(coalesce(p_description, ''));
  row public.food_logs;
begin
  if description = '' then
    raise exception 'log_meal: missing description';
  end if;
  if p_source not in ('text', 'photo', 'manual', 'saved', 'barcode') then
    raise exception 'log_meal: source must be text, photo, manual, saved or barcode (got %)', p_source;
  end if;
  if jsonb_typeof(p_items) is distinct from 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'log_meal: p_items must be a non-empty list: [{"name", "weight_g", "kcal", "protein_g", "carbs_g", "fat_g", "fiber_g"}]';
  end if;

  for item in select * from jsonb_array_elements(p_items) loop
    if coalesce(btrim(item ->> 'name'), '') = '' then
      raise exception 'log_meal: an item has no name: %', item;
    end if;
    if (item ->> 'kcal') is null or (item ->> 'kcal')::numeric < 0 then
      raise exception 'log_meal: "%" needs kcal >= 0', item ->> 'name';
    end if;
    if (item ->> 'weight_g') is null or (item ->> 'weight_g')::numeric <= 0 then
      raise exception 'log_meal: "%" needs weight_g > 0', item ->> 'name';
    end if;
    breakdown := breakdown || jsonb_build_array(jsonb_build_object(
      'id', upper(gen_random_uuid()::text),
      'name', btrim(item ->> 'name'),
      'weightG', round((item ->> 'weight_g')::numeric, 1),
      'kcal', round((item ->> 'kcal')::numeric),
      'proteinG', round(coalesce((item ->> 'protein_g')::numeric, 0), 1),
      'carbsG', round(coalesce((item ->> 'carbs_g')::numeric, 0), 1),
      'fatG', round(coalesce((item ->> 'fat_g')::numeric, 0), 1),
      'fiberG', round(coalesce((item ->> 'fiber_g')::numeric, 0), 1)
    ));
  end loop;

  if p_dairy and description not ilike '%(lácteo)%' then
    description := description || ' (lácteo)';
  end if;

  insert into public.food_logs (logged_at, description, kcal, protein_g, carbs_g, fat_g, fiber_g, source, breakdown)
  select p_logged_at, description,
         sum((b ->> 'kcal')::numeric)::integer,
         sum((b ->> 'proteinG')::numeric), sum((b ->> 'carbsG')::numeric),
         sum((b ->> 'fatG')::numeric), sum((b ->> 'fiberG')::numeric),
         p_source, breakdown
  from jsonb_array_elements(breakdown) b
  returning * into row;
  return row;
end $$;
comment on function public.log_meal(text, jsonb, timestamptz, text, boolean) is
  'Logs a meal. p_items: [{"name","weight_g","kcal","protein_g","carbs_g","fat_g","fiber_g"}] (macros for the amount eaten). p_dairy adds the "(lácteo)" mark. Reaches the iPhone on the next sync.';
revoke execute on function public.log_meal(text, jsonb, timestamptz, text, boolean) from public, anon, authenticated;

-- Row level security: only the owner (the service role bypasses RLS) --------------

do $$
declare t text;
begin
  foreach t in array array['profile','health_samples','food_logs','saved_foods','supplements','supplement_intakes',
    'medications','medication_doses','skin_routine_steps','skin_day_logs','exercises','workouts','workout_sets',
    'lab_panels','lab_results','health_events','sleep_nights','deleted_rows'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('create policy owner_all on public.%I for all to authenticated using ((select private.is_owner())) with check ((select private.is_owner()))', t);
  end loop;
end $$;
-- trash has RLS and no policy: only the service role reads it.
alter table public.trash enable row level security;

-- Storage: private bucket for AI-generated recipe photos -----------------------------

insert into storage.buckets (id, name, public) values ('recipe-photos', 'recipe-photos', false)
on conflict (id) do nothing;
create policy recipe_photos_owner on storage.objects for all to authenticated
  using (bucket_id = 'recipe-photos' and (select private.is_owner()))
  with check (bucket_id = 'recipe-photos' and (select private.is_owner()));

-- Views (security_invoker: they respect RLS like the tables) -------------------------

create view public.daily_summary with (security_invoker = true) as
with days as (
  select (logged_at at time zone 'Europe/Madrid')::date as day from public.food_logs
  union select (start_at at time zone 'Europe/Madrid')::date from public.health_samples where metric in ('weight', 'steps')
  union select day from public.skin_day_logs
  union select (started_at at time zone 'Europe/Madrid')::date from public.workouts
  union select day from public.sleep_nights
)
select d.day,
  (select sum(kcal) from public.food_logs f where (f.logged_at at time zone 'Europe/Madrid')::date = d.day) as kcal,
  (select sum(protein_g) from public.food_logs f where (f.logged_at at time zone 'Europe/Madrid')::date = d.day) as protein_g,
  (select bool_or(contains_dairy) from public.food_logs f where (f.logged_at at time zone 'Europe/Madrid')::date = d.day) as dairy,
  (select round(avg(value), 2) from public.health_samples s where s.metric = 'weight' and (s.start_at at time zone 'Europe/Madrid')::date = d.day) as weight_kg,
  (select sum(value) from public.health_samples s where s.metric = 'steps' and (s.start_at at time zone 'Europe/Madrid')::date = d.day) as steps,
  (select active_lesions from public.skin_day_logs k where k.day = d.day) as active_lesions,
  (select count(*) from public.workouts w where (w.started_at at time zone 'Europe/Madrid')::date = d.day) as workouts,
  (select count(*) from public.supplement_intakes i where i.day = d.day) as supplement_intakes,
  (select n.asleep_min from public.sleep_nights n where n.day = d.day) as sleep_min,
  (select n.score from public.sleep_nights n where n.day = d.day) as sleep_score
from days d;

-- Activity-adjusted goal, same rule as the app: base goal + active energy above the
-- mean of the previous 28 days (at least 7 days with data).
create view public.daily_energy_goal with (security_invoker = true) as
with active as (
  select (start_at at time zone 'Europe/Madrid')::date as day, sum(value) as active_kcal
  from public.health_samples where metric = 'active_kcal' group by 1
),
eaten as (
  select (logged_at at time zone 'Europe/Madrid')::date as day,
         sum(kcal) as kcal, sum(protein_g) as protein_g, sum(fiber_g) as fiber_g
  from public.food_logs group by 1
),
days as (select day from active union select day from eaten),
avg28 as (
  select d.day,
         (select case when count(*) >= 7 then round(avg(a.active_kcal)) end
            from active a
           where a.day between d.day - 28 and d.day - 1 and a.active_kcal > 0) as avg_active_kcal
  from days d
)
select d.day,
       p.goal_kcal as base_goal_kcal,
       a.active_kcal::int as active_kcal,
       v.avg_active_kcal::int as avg_active_kcal,
       greatest(0, coalesce(a.active_kcal, 0) - coalesce(v.avg_active_kcal, 0))::int as activity_bonus_kcal,
       (p.goal_kcal + greatest(0, coalesce(a.active_kcal, 0) - coalesce(v.avg_active_kcal, 0)))::int as goal_kcal,
       coalesce(e.kcal, 0)::int as eaten_kcal,
       (p.goal_kcal + greatest(0, coalesce(a.active_kcal, 0) - coalesce(v.avg_active_kcal, 0)) - coalesce(e.kcal, 0))::int as remaining_kcal,
       p.goal_protein_g,
       coalesce(e.protein_g, 0) as protein_g,
       coalesce(e.fiber_g, 0) as fiber_g
from days d
cross join public.profile p
left join active a on a.day = d.day
left join avg28 v on v.day = d.day
left join eaten e on e.day = d.day;

create view public.skin_weekly with (security_invoker = true) as
select date_trunc('week', day)::date as week_start,
       count(*) as days_logged,
       count(*) filter (where am_done) as am_done_days,
       count(*) filter (where pm_done) as pm_done_days,
       count(*) filter (where sunscreen_applied) as sunscreen_days,
       round(avg(active_lesions), 1) as avg_lesions,
       max(active_lesions) as max_lesions,
       round(avg(oiliness), 1) as avg_oiliness,
       round(avg(irritation), 1) as avg_irritation
from public.skin_day_logs
group by 1;

create view public.workout_overview with (security_invoker = true) as
select w.id,
       (w.started_at at time zone 'Europe/Madrid')::date as day,
       w.name, w.kind, w.duration_min, w.active_kcal, w.avg_hr,
       count(s.id) filter (where not s.is_warmup) as work_sets,
       round(sum(s.weight_kg * s.reps) filter (where not s.is_warmup), 1) as volume_kg,
       string_agg(distinct s.exercise_name, ', ') as exercises
from public.workouts w
left join public.workout_sets s on s.workout_id = w.id
group by w.id;

-- Estimated 1RM with the app's formula (Lombardi): weight × reps^0.1.
create view public.exercise_best_sets with (security_invoker = true) as
select s.exercise_name,
       (w.started_at at time zone 'Europe/Madrid')::date as day,
       count(*) as work_sets,
       max(s.weight_kg) as top_weight_kg,
       max(s.reps) as top_reps,
       round(max(s.weight_kg * power(s.reps, 0.1)), 1) as est_1rm_kg
from public.workout_sets s
join public.workouts w on w.id = s.workout_id
where not s.is_warmup
group by s.exercise_name, 2;

create view public.supplement_adherence with (security_invoker = true) as
with today as (select (now() at time zone 'Europe/Madrid')::date as d)
select s.id, s.name, s.active, s.dose, s.time_of_day, s.cadence,
       count(distinct i.day) filter (where i.day > today.d - 7) as days_taken_last_7,
       count(distinct i.day) filter (where i.day > today.d - 30) as days_taken_last_30,
       max(i.day) as last_taken
from public.supplements s
cross join today
left join public.supplement_intakes i on i.supplement_id = s.id
group by s.id, today.d;

create view public.lab_latest with (security_invoker = true) as
select distinct on (r.marker)
       r.marker, r.value, r.unit, r.ref_low, r.ref_high,
       case when r.ref_low is not null and r.value < r.ref_low then 'bajo'
            when r.ref_high is not null and r.value > r.ref_high then 'alto'
            else 'en rango' end as flag,
       p.taken_on, p.source
from public.lab_results r
join public.lab_panels p on p.id = r.panel_id
order by r.marker, p.taken_on desc;

-- Each night with what happened before bed.
create view public.sleep_with_context with (security_invoker = true) as
select n.day, n.bedtime, n.sleep_onset, n.wake_time, n.asleep_min, n.score,
       n.deep_min, n.rem_min, n.core_min, n.awake_min, n.awakenings,
       n.hrv_ms, n.hrv_rmssd_ms, n.heart_rate_min, n.respiratory_rate, n.wrist_temp_c,
       meals.last_meal_at,
       round(extract(epoch from n.bedtime - meals.last_meal_at) / 60)::int as dinner_gap_min,
       meals.kcal_8h,
       (select bool_or(f.contains_dairy) from public.food_logs f
         where f.logged_at < n.bedtime and f.logged_at >= n.bedtime - interval '12 hours') as dairy_12h,
       (select max(f.logged_at) from public.food_logs f
         where f.logged_at < n.bedtime and f.logged_at >= n.bedtime - interval '16 hours'
           and f.description ~* '\m(café|cafe|cafes|cafés|coffee|espresso|expreso|cortado|capuchino|cappuccino|latte|carajillo|coca[- ]?cola|cola zero|pepsi|red bull|monster|bebida energética|matcha|té (verde|negro|rojo|chai)|chai|yerba mate|pre-?entreno|pre-?workout|cafeína|caffeine)\M'
           and f.description !~* 'descafeinado|decaf') as last_caffeine_at,
       (select string_agg(s.name, ', ' order by i.taken_at) from public.supplement_intakes i
          join public.supplements s on s.id = i.supplement_id
         where i.taken_at >= n.bedtime - interval '6 hours' and i.taken_at <= n.bedtime + interval '30 minutes') as evening_supplements,
       w.name as workout,
       w.started_at as workout_at,
       round(extract(epoch from n.bedtime - (w.started_at + make_interval(mins => coalesce(w.duration_min, 60)))) / 60)::int as workout_gap_min
from public.sleep_nights n
left join lateral (
  select max(f.logged_at) as last_meal_at, sum(f.kcal) as kcal_8h
  from public.food_logs f
  where f.logged_at < n.bedtime and f.logged_at >= n.bedtime - interval '8 hours'
) meals on true
left join lateral (
  select w.name, w.started_at, w.duration_min
  from public.workouts w
  where w.started_at < n.bedtime and w.started_at >= n.bedtime - interval '16 hours'
  order by w.started_at desc limit 1
) w on true;

-- Last step -------------------------------------------------------------------------
-- 1. Create your user in Authentication › Users (email + password).
-- 2. Allow it:  insert into public.app_owner (uid) values ('<your auth user id>');
