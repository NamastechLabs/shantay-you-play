# Voting status ("¿Quién ya votó?")

Status: **implemented** (DRG-39).

While the week's runway is in `voting`, the home page shows a card with one pill per voter: avatar, drag name and a mark. **Green with ✓** = already voted, **grey with ○** = not yet. A line above the pills gives the count in a playful tone ("3 de 8 ya soltaron su Top 3", "¡Todas soltaron su Top 3!…"). The component is [`VotingStatusBadges`](../app/components/VotingStatusBadges.vue); colors come from theme tokens (`--color-success`, `--color-surface-raised`...), and the state is also given by the mark and by hidden text, never by color alone.

## Who is listed

- Queens of the runway's season (`season_participants`) and judges.
- **Not listed:** special guests (`invitado`, their ballots are anonymous) and, in a final, the finalists (they do not vote in it).
- Special guests do not see the card either.

## Data and privacy

`votes` is protected by RLS: during voting each person only reads their own ballot. So the page cannot query it. The migration `20261218000000_runway_voting_status.sql` adds `runway_voting_status(p_runway_id)`, a `security definer` function that returns `participant_id`, `name`, `drag_name`, `avatar_url`, `role` and `has_voted` and **never the picks**. It returns rows only for a runway in `voting` that the caller can access.

## Refresh

The data is loaded with the rest of the home data (`loadVotingStatus` in [`pages/index.vue`](../app/pages/index.vue)) and then polled every 30 s (`VOTING_STATUS_REFRESH_MS`) while the tab is visible and the runway is in voting. There is no realtime on `votes`: its events would reveal who voted to people who should not know, and the table is not in the realtime publication.

## Release

Adds a migration: apply it to Supabase **before** merging.
