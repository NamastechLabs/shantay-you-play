# Season rules: semi-final and final (DRG-33)

A season can define **special runways** by week number. For the current season: **week 13 = semi-final** (4 queens eliminated) and **week 20 = grand final** (Top 3 compete). Both are data, not code: a judge edits them in `/admin/seasons/[id]/rules` ("Reglas" tab).

## Data model (migration `20261217000000_season_rules.sql`)

| Table / column | Purpose |
|----------------|---------|
| `season_rules` | One row per `(season, kind)`: `kind` (`semifinal` / `final`), `week_number`, `eliminated_count` (semi-final) or `finalists_count` + `finalists_source` (final). A season cannot use the same week for both. |
| `finalists_source` | `last_runway` (ranking of the last runway before the final; the choice for the current season) or `season_points` (points added up over the previous runways). |
| `season_eliminations` | Queens eliminated in a season and the runway where it happened. |
| `runway_finalists` | Queens that compete in a final runway. |
| `categories.audience` | `everyone` (default), `finalists` or `non_finalists`. |

RLS: everyone signed in can read; only judges write.

## Rules enforced in the database

- `is_runway_contestant`: when a runway has finalists, only they are valid picks, so ballots only rank finalists.
- Trigger `votes_guard_final_voters`: a finalist cannot vote in her own final (she cannot rank herself and there would be only two rivals for a Top 3).
- Trigger `looks_guard_audience`: a look only goes in a category whose audience includes the queen. `non_finalists` categories need the finalists to be confirmed first.
- Eliminated queens are **not** removed from the season: they keep voting and uploading looks. They are only left out of the final's proposal.

## Who sees which category (audience)

| Category | Finalists | Other queens | Jury and special guests |
|----------|-----------|--------------|-------------------------|
| Todas las reinas | yes | yes | yes |
| Solo las finalistas | yes | no | no |
| Resto de reinas | no | yes (once the finalists are confirmed) | yes |

`isCategoryOpenTo` / `categoriesForViewer` (`app/utils/seasonRules.ts`) apply it on the homepage (all runways it lists) and the Werk Room. In the admin looks page (`/admin/runways/[id]/looks`) the queens list only has the queens who walk the selected category, and the jury tab and its paste dialog hide the finalists-only categories. The database also enforces it: `looks_guard_audience` for queens and `jury_looks_guard_audience` (migration `20261217000100_jury_look_audience.sql`) for the jury.

**From the runway stage on** (runway, voting, reveal, closed) the homepage only lists the categories the finalists walk (`competingCategories`), for everybody; the per-person filter above only applies in the Werk Room. The homepage jury section still reads the jury's looks from every category of the runway, because the jury walks the "rest of the queens" category.

On the public runway page (`/runways/[id]`) the categories of the rest of the queens are not galleries of the competition: after the jury they appear in a block with the jury's layout (`JuryLooks`) under the heading **"Las que brillaron en el camino"** , followed by the finalists' categories. In a final the **jury's looks** also go in that block, under "El jurado" and before the other queens, never inside a finalists' category (each card names its category when the runway has several). In a final, the looks that non-finalists upload to a category open to everyone ("Todas las reinas") also go in that block, not in the category gallery, so the gallery only has the finalists. This lets a final share some categories between finalists and the rest and use "Solo las finalistas" / "Resto de reinas" only when they must differ.

The homepage shows the jury's looks in the runway, voting and reveal stages (what the database returns is unchanged: DRG-1 hides looks from non-judges until voting).

## Admin flow

1. Season > **Reglas**: activate the semi-final and the final with their week and numbers.
2. Semi-final runway (admin runway page, "Semifinal" section): once the runway is `closed`, the page proposes the queens with the fewest points; the judge adjusts and confirms exactly N queens.
3. Final runway ("Gran final" section): before opening the Werk Room, the page proposes the best N queens (not eliminated) from `finalists_source`; the judge confirms them. Then, in Categorías, create one category with "Quién desfila" = *Solo las finalistas* and another with *Resto de reinas*.

## Player side

- Werk Room (`/semana/[week]/werk-room`): each queen only sees the categories of her audience.
- Vote (`/runways/[id]/vote`): only finalists' looks are shown; finalists see a notice instead of the ballot.
- Rankings and results are unchanged: they only contain finalists because only finalists can be picked.

- A **Semifinal / Gran final** badge (`badge--special`) shows on the homepage hero and the runway page, and in the kicker of the vote and Werk Room pages, matched by season and week number.

- The full-screen Top 3 reveal (`RevealStage`, prop `special`) shows a wide badge at the top once the blackout ends. In the **semi-final** it also replaces the suspense line with an opening line, "Las reinas del top 3 que pasan a la final son…" (highlighted, word by word), and the kicker of each queen reads "Pasan a la final". With reduced motion the result shows at once with the badge.

### Grand final reveal

In the final (`special = 'final'`) the full-screen reveal says "Las finalistas de la temporada N" (kicker of each finalist) and "La reina de la temporada N es…" (suspense line). `N` is the season name without a leading "Temporada " (so "Temporada 1" gives "1"; a season named "Invierno" gives "Invierno"). On the winner step, two velvet curtains, tinted with the theme's primary colour, stay closed for a beat with a pulsing light between them, then open from the centre to both sides over a pink glitter background (`public/images/finale-glitter-bg.jpg`); the title, the winner, the sound and the confetti wait for the curtains (`FINALE_SHIFT_S`). With reduced motion there are no curtains: the glitter background and the result show at once.

- The "Las finalistas de la temporada N" heading of the final is a sequin banner (`.finalists-title`: glitter background under a dark-pink veil, ♛ at the start and left-aligned text, which wraps in two lines on phones; light sweep unless reduced motion).

### Season review (DRG-36)

When the **final** goes from `werk_room` to `runway` while the homepage is open, the intro video plays and, when it closes (ended or skipped), [`SeasonSummary`](../app/components/SeasonSummary.vue) takes over: a full-screen, video-style review in the format of the [voting summary](runway-voting-summary.md) (title, scenes, closing card with **A la pasarela** / **Repetir el resumen**). Anyone arriving later gets a **Ver el resumen de la temporada** button next to the intro one while the final is on the runway. The intro watched again from its button does not lead to the review.

- **Who:** every queen with a scored look, finalists or not (it is the season's "reencuentro").
- **Best / worst:** votes rank queens per runway, not looks, so a look is "voted" through its runway. `useRunwayResults.loadSeasonReview` calls `runway_ranking` for every `closed` runway of the active season; for each queen the best moment is her first look of the runway where she got the most `total_points` and the worst the one with the fewest. A draw goes to the latest week. A queen with a single scored runway (or the same points everywhere) only has a best moment.
- **Animation (film frames):** unlike the voting summary, each scene is a full-screen layer. The incoming one bursts up from the bottom with an exponential ease-out (`cubic-bezier(0.16, 1, 0.3, 1)`, 1.1 s) while the one underneath scales to 0.92, dims (`brightness(0.5)`) and shifts up; the new frame also stretches (`scaleY`) and blurs at the start and sharpens as it slows down. Only `transform`, `opacity` and `filter` animate, and only the previous and next layers are in the page. Besides the timeline, click, wheel, swipe and arrow/page keys move one frame at a time (a 700 ms lock stops fast gestures from skipping frames). Under reduced motion the scenes are a static list.
- Scenes per queen: "Su mejor momento · Semana N" and "Su momento más difícil · Semana N". Nothing is shown when the season has no closed runway. No database changes.

## Known limits

- The runway "looks missing" count in the admin counts every contestant for every category, ignoring the audience.
