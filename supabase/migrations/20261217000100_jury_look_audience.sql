-- =============================================================================
-- Migration: the jury walks like the non-finalist queens (DRG-33)
--
-- A judge (or special guest) never competes in a final, so their look cannot go
-- in a category reserved for the finalists.
-- =============================================================================
begin;

create or replace function public.guard_jury_look_audience()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if exists (
    select 1
    from public.categories c
    where c.id = new.category_id
      and c.audience = 'finalists'
  ) then
    raise exception 'This category is only for the finalists' using errcode = '23514';
  end if;
  return new;
end;
$$;

create trigger jury_looks_guard_audience
  before insert or update of category_id on public.jury_looks
  for each row execute function public.guard_jury_look_audience();

commit;
