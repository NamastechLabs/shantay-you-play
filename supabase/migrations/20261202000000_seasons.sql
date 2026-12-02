-- =============================================================================
-- Migration: seasons (DRG-31)
--
-- A season groups runways and has its own participants:
--   seasons             name, optional runway limit, status (draft / active / closed)
--   runways.season_id   every runway belongs to one season; week_number is unique per season
--   season_participants which queens play in each season (the global participants
--                       table stays the directory of everyone)
--
-- Rules:
--   * only one season can be 'active' at a time (partial unique index)
--   * a season cannot hold more runways than total_runways (NULL = no limit)
--   * only members of the season can vote and upload looks in its runways;
--     judges (jurado) and special guests (invitado) are exempt
--
-- Existing data: one active season "Temporada 1" receives every runway and every
-- contestant.
-- =============================================================================
begin;

create type public.season_status as enum ('draft', 'active', 'closed');

-- -----------------------------------------------------------------------------
-- seasons
-- -----------------------------------------------------------------------------
create table public.seasons (
  id             uuid        primary key default gen_random_uuid(),
  name           text        not null check (char_length(trim(name)) between 1 and 100),
  total_runways  integer     check (total_runways > 0),
  status         public.season_status not null default 'draft',
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create index seasons_status_idx on public.seasons (status);

-- At most one active season
create unique index seasons_single_active_idx on public.seasons ((status)) where status = 'active';

create trigger seasons_set_updated_at before update on public.seasons
  for each row execute function public.set_updated_at();

insert into public.seasons (name, status) values ('Temporada 1', 'active');

-- -----------------------------------------------------------------------------
-- runways belong to a season
-- -----------------------------------------------------------------------------
alter table public.runways
  add column season_id uuid references public.seasons (id) on delete restrict;

update public.runways set season_id = (select s.id from public.seasons s limit 1);

alter table public.runways alter column season_id set not null;

alter table public.runways drop constraint runways_week_number_key;
alter table public.runways add constraint runways_season_week_key unique (season_id, week_number);

-- season_id is covered by the leading column of runways_season_week_key

-- A season cannot hold more runways than its total
create or replace function public.enforce_season_total_runways()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  v_total integer;
begin
  select s.total_runways into v_total from public.seasons s where s.id = new.season_id;

  if v_total is not null and (
    select count(*) from public.runways r where r.season_id = new.season_id and r.id <> new.id
  ) >= v_total then
    raise exception 'The season already has its % runways', v_total using errcode = '23514';
  end if;

  return new;
end;
$$;

create trigger runways_enforce_season_total
  before insert or update of season_id on public.runways
  for each row execute function public.enforce_season_total_runways();

-- The total cannot be lowered under the runways the season already has
create or replace function public.guard_season_total_runways()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.total_runways is not null and (
    select count(*) from public.runways r where r.season_id = new.id
  ) > new.total_runways then
    raise exception 'The season already has more than % runways', new.total_runways using errcode = '23514';
  end if;

  return new;
end;
$$;

create trigger seasons_guard_total
  before update of total_runways on public.seasons
  for each row execute function public.guard_season_total_runways();

-- -----------------------------------------------------------------------------
-- season_participants
-- -----------------------------------------------------------------------------
create table public.season_participants (
  season_id       uuid        not null references public.seasons (id) on delete cascade,
  participant_id  uuid        not null references public.participants (id) on delete cascade,
  created_at      timestamptz not null default now(),
  primary key (season_id, participant_id)
);

create index season_participants_participant_id_idx on public.season_participants (participant_id);

insert into public.season_participants (season_id, participant_id)
select (select s.id from public.seasons s limit 1), p.id
from public.participants p
where p.role = 'concursante';

-- -----------------------------------------------------------------------------
-- Helpers
-- -----------------------------------------------------------------------------
-- Can the signed-in user play in the season of this runway? Judges and special
-- guests are not tied to a season (guests have their own invitations).
create or replace function public.is_runway_season_member(p_runway_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select
    public.is_jurado()
    or public.is_guest()
    or exists (
      select 1
      from public.runways r
      join public.season_participants sp on sp.season_id = r.season_id
      where r.id = p_runway_id
        and sp.participant_id = (select public.current_participant_id())
    );
$$;

create or replace function public.is_category_season_member(p_category_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (
      select public.is_runway_season_member(c.runway_id)
      from public.categories c
      where c.id = p_category_id
    ),
    false
  );
$$;

revoke execute on function public.is_runway_season_member(uuid)  from public, anon;
revoke execute on function public.is_category_season_member(uuid) from public, anon;
grant  execute on function public.is_runway_season_member(uuid)  to authenticated;
grant  execute on function public.is_category_season_member(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- Privileges + RLS (draft seasons are only visible to judges)
-- -----------------------------------------------------------------------------
revoke all on public.seasons             from anon, authenticated;
revoke all on public.season_participants from anon, authenticated;
grant select, insert, update, delete on public.seasons             to authenticated;
grant select, insert, delete         on public.season_participants to authenticated;
grant select, insert, update, delete on public.seasons             to service_role;
grant select                         on public.season_participants to service_role;

alter table public.seasons enable row level security;
alter table public.season_participants enable row level security;

create policy seasons_select on public.seasons
  for select to authenticated
  using (status <> 'draft' or (select public.is_jurado()));

create policy seasons_insert_jurado on public.seasons
  for insert to authenticated
  with check ((select public.is_jurado()));

create policy seasons_update_jurado on public.seasons
  for update to authenticated
  using      ((select public.is_jurado()))
  with check ((select public.is_jurado()));

create policy seasons_delete_jurado on public.seasons
  for delete to authenticated
  using ((select public.is_jurado()));

create policy season_participants_select on public.season_participants
  for select to authenticated
  using (
    participant_id = (select public.current_participant_id())
    or (select public.is_jurado())
  );

create policy season_participants_insert_jurado on public.season_participants
  for insert to authenticated
  with check ((select public.is_jurado()));

create policy season_participants_delete_jurado on public.season_participants
  for delete to authenticated
  using ((select public.is_jurado()));

-- -----------------------------------------------------------------------------
-- Votes: only season members cast or change a ballot
-- (same policies as 20261107000100_runway_guests.sql plus is_runway_season_member)
-- -----------------------------------------------------------------------------
drop policy votes_insert_own on public.votes;
drop policy votes_update_own on public.votes;

create policy votes_insert_own on public.votes
  for insert to authenticated
  with check (
    voter_id = (select public.current_participant_id())
    and public.can_access_runway(runway_id)
    and public.is_runway_season_member(runway_id)
    and public.runway_has_status(runway_id, array['voting']::public.runway_status[])
    and (select public.current_participant_id()) not in (top_1_participant_id, top_2_participant_id, top_3_participant_id)
    and public.is_runway_contestant(runway_id, top_1_participant_id)
    and public.is_runway_contestant(runway_id, top_2_participant_id)
    and public.is_runway_contestant(runway_id, top_3_participant_id)
  );

create policy votes_update_own on public.votes
  for update to authenticated
  using (
    voter_id = (select public.current_participant_id())
    and public.can_access_runway(runway_id)
    and public.is_runway_season_member(runway_id)
    and public.runway_has_status(runway_id, array['voting']::public.runway_status[])
  )
  with check (
    voter_id = (select public.current_participant_id())
    and public.can_access_runway(runway_id)
    and public.is_runway_season_member(runway_id)
    and public.runway_has_status(runway_id, array['voting']::public.runway_status[])
    and (select public.current_participant_id()) not in (top_1_participant_id, top_2_participant_id, top_3_participant_id)
    and public.is_runway_contestant(runway_id, top_1_participant_id)
    and public.is_runway_contestant(runway_id, top_2_participant_id)
    and public.is_runway_contestant(runway_id, top_3_participant_id)
  );

-- -----------------------------------------------------------------------------
-- Looks: only season members upload their own looks
-- (same policies as 20261103000100_werk_room_self_upload.sql plus the season check)
-- -----------------------------------------------------------------------------
drop policy looks_insert_own on public.looks;
drop policy looks_update_own on public.looks;

create policy looks_insert_own on public.looks
  for insert to authenticated
  with check (
    participant_id = (select public.current_participant_id())
    and uploaded_by = (select public.current_participant_id())
    and public.is_category_season_member(category_id)
    and public.category_has_status(category_id, array['werk_room']::public.runway_status[])
    and exists (
      select 1
      from public.participants p
      where p.id = looks.participant_id
        and p.role = 'concursante'
    )
  );

create policy looks_update_own on public.looks
  for update to authenticated
  using (
    participant_id = (select public.current_participant_id())
    and public.is_category_season_member(category_id)
    and public.category_has_status(category_id, array['werk_room']::public.runway_status[])
  )
  with check (
    participant_id = (select public.current_participant_id())
    and public.is_category_season_member(category_id)
    and public.category_has_status(category_id, array['werk_room']::public.runway_status[])
  );

commit;
