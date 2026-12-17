# Seasons (DRG-31)

A **season** sits on top of runways and participants. Every runway belongs to one season, and each season has its own participants. `/admin/participants` stays the general directory of everyone; who actually plays is decided per season.

Semi-final / final rules built on top of seasons are documented in [season-rules.md](season-rules.md) (DRG-33).

## Data model (migration `20261202000000_seasons.sql`)

| Table | Columns |
|-------|---------|
| `seasons` | `id`, `name`, `total_runways` (nullable: no limit), `status` (`season_status`: `draft`, `active`, `closed`), timestamps |
| `season_participants` | `season_id`, `participant_id` (composite PK), `created_at` |
| `runways` | new `season_id` (not null). `week_number` is unique **per season** (`runways_season_week_key`) |

Rules enforced in the database:

- **One active season**: partial unique index `seasons_single_active_idx`. Activating a second one fails with a unique violation (the UI says to close the current one first).
- **Runway limit**: trigger `runways_enforce_season_total` rejects a runway beyond `total_runways`; `seasons_guard_total` rejects lowering the total under the runways already created.
- **Only members play**: `votes_insert_own`, `votes_update_own`, `looks_insert_own` and `looks_update_own` also require `is_runway_season_member` / `is_category_season_member`. Judges and special guests are exempt (guests are covered by their runway invitations).
- **RLS**: seasons are readable by everyone except `draft` ones (judges only); only judges write seasons and season participants. A user reads their own `season_participants` rows, judges read all.

Existing data: the migration creates an active **"Temporada 1"**, assigns every runway to it and adds every contestant.

## Admin UI

Admin lists use the shared `.table-card` + `.table.table--stack` (clickable rows with `.table__row--link`, stacked cards under 40rem), like the runways list. New admin lists should do the same instead of `.row-list`.

- `/admin/seasons`: list and a "Nueva temporada" modal (name, optional total, status) that opens the new season. Linked from the user menu ("Temporadas").
- `/admin/seasons/[id]`: season page with the same layout system as the runway page (`[id].vue` layout + tabs + `useAdminSeason()`):
  - **General** (`[id]/index.vue`): edit name, optional total and status.
  - **Participantes** (`[id]/participants.vue`): the season's contestants with "Quitar"; the "+ Añadir" button opens a dialog with the available contestants (one by one or "Añadir a todas").
- `/admin/runways` (Semanas tab): a season selector (active season by default) filters the runways; new runways are created in the selected season, and the button is disabled when the season is full.
- `/admin/runways/[id]/looks`: the "Reinas" tab lists the queens of the runway's season.

## Player side

The homepage, `/runways/past`, `/semana/[week]/*` and `server/api/commentary/runway.get.ts` only read runways of the **active** season (`seasons!inner(status)` + `.eq('seasons.status', 'active')`), so the same week number can exist in different seasons. The homepage hero shows the season name in the kicker (`Temporada 1 · Semana 8 · …`, each piece non-breaking so phones wrap between pieces) and in the "Semanas pasadas" link.

## Known limits

- Band (group) assignment in `AdminCategoryGroups` still lists every contestant, and group-category ballots (`submit_ranking_ballot`, `category_queen_votes`) are not tied to season membership: bands are assigned by judges.
- Storage upload policies are not season-aware: without a `looks` row (which is season-gated) an uploaded file is not visible anywhere.
- Promoting a guest to contestant (DRG-21) does not add them to a season: add them in `/admin/seasons/[id]`.
- `seed.sql` assigns the seed runways to the migration's season and adds every contestant to it.
