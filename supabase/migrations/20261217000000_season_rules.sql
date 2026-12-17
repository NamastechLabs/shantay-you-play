-- =============================================================================
-- Migration: season rules, semi-final and final (DRG-33)
--
--   season_rules        a special runway of a season: which week it is and its rule
--                         semifinal: everyone plays, eliminated_count queens are eliminated
--                         final:     only finalists_count queens compete for the title
--   season_eliminations queens eliminated in the semi-final (confirmed by a judge)
--   runway_finalists    queens who compete in a final runway (confirmed by a judge)
--   categories.audience who walks a category: everyone, finalists only, or the rest
--
-- Rules enforced in the database:
--   * a runway with finalists only takes picks among them (is_runway_contestant)
--   * finalists do not vote in their own final (they cannot rank themselves)
--   * a look only goes in a category whose audience includes the queen
-- Eliminated queens stay in the season: they keep voting and uploading looks.
-- =============================================================================
begin;

create type public.season_rule_kind     as enum ('semifinal', 'final');
create type public.finalists_source     as enum ('last_runway', 'season_points');
create type public.category_audience    as enum ('everyone', 'finalists', 'non_finalists');

-- -----------------------------------------------------------------------------
-- season_rules
-- -----------------------------------------------------------------------------
create table public.season_rules (
  id                uuid        primary key default gen_random_uuid(),
  season_id         uuid        not null references public.seasons (id) on delete cascade,
  kind              public.season_rule_kind not null,
  week_number       integer     not null check (week_number > 0),
  eliminated_count  integer     check (eliminated_count > 0),
  finalists_count   integer     check (finalists_count > 0),
  finalists_source  public.finalists_source,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  constraint season_rules_season_kind_key unique (season_id, kind),
  constraint season_rules_season_week_key unique (season_id, week_number),
  constraint season_rules_kind_fields check (
    (kind = 'semifinal' and eliminated_count is not null and finalists_count is null and finalists_source is null)
    or
    (kind = 'final' and finalists_count is not null and finalists_source is not null and eliminated_count is null)
  )
);

create trigger season_rules_set_updated_at before update on public.season_rules
  for each row execute function public.set_updated_at();

-- -----------------------------------------------------------------------------
-- season_eliminations / runway_finalists
-- -----------------------------------------------------------------------------
create table public.season_eliminations (
  season_id       uuid        not null references public.seasons (id) on delete cascade,
  participant_id  uuid        not null references public.participants (id) on delete cascade,
  runway_id       uuid        not null references public.runways (id) on delete cascade,
  created_at      timestamptz not null default now(),
  primary key (season_id, participant_id)
);

create index season_eliminations_participant_id_idx on public.season_eliminations (participant_id);
create index season_eliminations_runway_id_idx      on public.season_eliminations (runway_id);

create table public.runway_finalists (
  runway_id       uuid        not null references public.runways (id) on delete cascade,
  participant_id  uuid        not null references public.participants (id) on delete cascade,
  created_at      timestamptz not null default now(),
  primary key (runway_id, participant_id)
);

create index runway_finalists_participant_id_idx on public.runway_finalists (participant_id);

-- -----------------------------------------------------------------------------
-- categories.audience
-- -----------------------------------------------------------------------------
alter table public.categories
  add column audience public.category_audience not null default 'everyone';

-- -----------------------------------------------------------------------------
-- Helpers
-- -----------------------------------------------------------------------------
create or replace function public.runway_has_finalists(p_runway_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.runway_finalists f where f.runway_id = p_runway_id);
$$;

create or replace function public.is_runway_finalist(p_runway_id uuid, p_participant_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.runway_finalists f
    where f.runway_id = p_runway_id
      and f.participant_id = p_participant_id
  );
$$;

revoke execute on function public.runway_has_finalists(uuid)          from public, anon;
revoke execute on function public.is_runway_finalist(uuid, uuid)      from public, anon;
grant  execute on function public.runway_has_finalists(uuid)          to authenticated;
grant  execute on function public.is_runway_finalist(uuid, uuid)      to authenticated;

-- A valid pick has a look in the runway and, when the runway has finalists, is one of them
create or replace function public.is_runway_contestant(
  p_runway_id      uuid,
  p_participant_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.looks l
    join public.categories c on c.id = l.category_id
    where c.runway_id = p_runway_id
      and l.participant_id = p_participant_id
  )
  and (
    not public.runway_has_finalists(p_runway_id)
    or public.is_runway_finalist(p_runway_id, p_participant_id)
  );
$$;

-- Finalists compete in their final, they do not vote in it
create or replace function public.guard_final_voters()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if public.is_runway_finalist(new.runway_id, new.voter_id) then
    raise exception 'Finalists do not vote in their own final' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger votes_guard_final_voters
  before insert or update on public.votes
  for each row execute function public.guard_final_voters();

-- A look only goes in a category whose audience includes the queen
create or replace function public.guard_look_audience()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_audience  public.category_audience;
  v_runway_id uuid;
  v_finalist  boolean;
begin
  select c.audience, c.runway_id into v_audience, v_runway_id
  from public.categories c
  where c.id = new.category_id;

  if v_audience = 'everyone' then
    return new;
  end if;

  v_finalist := public.is_runway_finalist(v_runway_id, new.participant_id);

  if (v_audience = 'finalists' and not v_finalist)
     or (v_audience = 'non_finalists' and (v_finalist or not public.runway_has_finalists(v_runway_id))) then
    raise exception 'This category is not open to this queen' using errcode = '23514';
  end if;

  return new;
end;
$$;

create trigger looks_guard_audience
  before insert or update of category_id, participant_id on public.looks
  for each row execute function public.guard_look_audience();

-- -----------------------------------------------------------------------------
-- Privileges + RLS: everyone who can see the season reads, only judges write
-- -----------------------------------------------------------------------------
revoke all on public.season_rules        from anon, authenticated;
revoke all on public.season_eliminations from anon, authenticated;
revoke all on public.runway_finalists    from anon, authenticated;
grant select, insert, update, delete on public.season_rules        to authenticated;
grant select, insert, delete         on public.season_eliminations to authenticated;
grant select, insert, delete         on public.runway_finalists    to authenticated;
grant select                         on public.season_rules        to service_role;
grant select                         on public.season_eliminations to service_role;
grant select                         on public.runway_finalists    to service_role;

alter table public.season_rules        enable row level security;
alter table public.season_eliminations enable row level security;
alter table public.runway_finalists    enable row level security;

create policy season_rules_select on public.season_rules
  for select to authenticated using (true);
create policy season_rules_insert_jurado on public.season_rules
  for insert to authenticated with check ((select public.is_jurado()));
create policy season_rules_update_jurado on public.season_rules
  for update to authenticated
  using ((select public.is_jurado())) with check ((select public.is_jurado()));
create policy season_rules_delete_jurado on public.season_rules
  for delete to authenticated using ((select public.is_jurado()));

create policy season_eliminations_select on public.season_eliminations
  for select to authenticated using (true);
create policy season_eliminations_insert_jurado on public.season_eliminations
  for insert to authenticated with check ((select public.is_jurado()));
create policy season_eliminations_delete_jurado on public.season_eliminations
  for delete to authenticated using ((select public.is_jurado()));

create policy runway_finalists_select on public.runway_finalists
  for select to authenticated using (true);
create policy runway_finalists_insert_jurado on public.runway_finalists
  for insert to authenticated with check ((select public.is_jurado()));
create policy runway_finalists_delete_jurado on public.runway_finalists
  for delete to authenticated using ((select public.is_jurado()));

commit;
