-- -----------------------------------------------------------------------------
-- Migration: who has already voted in a runway (DRG-39)
--
-- While a runway is in voting, RLS only lets each person read their own ballot.
-- The home page shows who has voted and who has not, so this function returns
-- exactly that and nothing else: never the picks.
--   * Only for a runway in 'voting' the caller can access; otherwise no rows.
--   * Listed: the queens of the runway's season and the judges. Special guests
--     are left out (their ballots stay anonymous) and so are the finalists of a
--     final (they do not vote in it).
-- -----------------------------------------------------------------------------
create or replace function public.runway_voting_status(p_runway_id uuid)
returns table (
  participant_id uuid,
  name           text,
  drag_name      text,
  avatar_url     text,
  role           public.participant_role,
  has_voted      boolean
)
language sql
stable
security definer
set search_path = ''
as $$
  select
    p.id,
    p.name,
    p.drag_name,
    p.avatar_url,
    p.role,
    exists (
      select 1
      from public.votes v
      where v.runway_id = r.id
        and v.voter_id = p.id
    )
  from public.runways r
  join public.participants p on p.role <> 'invitado'
  where r.id = p_runway_id
    and r.status = 'voting'
    and public.can_access_runway(r.id)
    and (
      p.role = 'jurado'
      or exists (
        select 1
        from public.season_participants sp
        where sp.season_id = r.season_id
          and sp.participant_id = p.id
      )
    )
    and not public.is_runway_finalist(r.id, p.id)
  order by coalesce(p.drag_name, p.name);
$$;

revoke execute on function public.runway_voting_status(uuid) from public, anon;
grant  execute on function public.runway_voting_status(uuid) to authenticated;
