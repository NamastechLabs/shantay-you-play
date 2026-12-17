export interface RunwayQueen {
  /** The queen's participant id */
  id: string
  /** 1 = winner */
  place: number
  /** Photo of her first look of the runway */
  image_url: string
  name: string
}

export interface RevealBand {
  /** The group id */
  id: string
  name: string
  /** First photo of the band */
  image_url: string
  /** 1 = winner (both bands are 1 on a draw) */
  place: 1 | 2
}

/** One look of a queen in the season review */
export interface SeasonReviewLook {
  /** Photo of her first look of that runway */
  url: string
  weekNumber: number
  points: number
}

/** A queen's best and worst moment of the season (DRG-36) */
export interface SeasonReviewQueen {
  id: string
  name: string
  /** Her look of the runway where she got the most points */
  best: SeasonReviewLook
  /** Her look of the runway where she got the fewest points; null when it would repeat the best one */
  worst: SeasonReviewLook | null
}

/**
 * Results are per queen, not per look: a queen walks one look per category, so
 * her photo here is the first look she uploaded in the runway.
 */
export function useRunwayResults() {
  const supabase = useSupabaseClient()

  /** Top 3 queens of a runway; empty until it reaches 'reveal'. */
  async function loadTopThree(runwayId: string): Promise<RunwayQueen[]> {
    const { data: ranking, error: rankingError } = await supabase.rpc('runway_top_three', { p_runway_id: runwayId })
    if (rankingError) throw rankingError
    if (!ranking.length) return []

    const { data: looks, error: looksError } = await supabase
      .from('looks')
      .select('participant_id, image_url, participant:participants!looks_participant_id_fkey(name, drag_name), category:categories!looks_category_id_fkey!inner(runway_id)')
      .eq('category.runway_id', runwayId)
      .in('participant_id', ranking.map(row => row.participant_id))
      .order('created_at', { ascending: true })
    if (looksError) throw looksError

    const queens: RunwayQueen[] = []
    for (const row of ranking) {
      const look = looks.find(candidate => candidate.participant_id === row.participant_id)
      if (look) {
        queens.push({
          id: row.participant_id,
          place: row.place,
          image_url: look.image_url,
          name: look.participant.drag_name ?? look.participant.name,
        })
      }
    }
    return queens
  }

  /** Winner (1st place) of each runway, keyed by runway id. Runways without votes are omitted. */
  async function loadWinners(runwayIds: string[]): Promise<Record<string, RunwayQueen>> {
    const topThrees = await Promise.all(runwayIds.map(async runwayId => ({
      runwayId,
      winner: (await loadTopThree(runwayId)).find(queen => queen.place === 1),
    })))

    const winners: Record<string, RunwayQueen> = {}
    for (const { runwayId, winner } of topThrees) {
      if (winner) winners[runwayId] = winner
    }
    return winners
  }

  /**
   * The two bands of a group category with who won the jury's band vote (public from 'reveal').
   * Empty when nobody has voted yet or a band has no photo.
   */
  async function loadBandResult(categoryId: string): Promise<RevealBand[]> {
    const [result, groups, photos] = await Promise.all([
      supabase.rpc('category_group_result', { p_category_id: categoryId }),
      supabase.from('category_groups').select('id, name').eq('category_id', categoryId).order('position'),
      supabase.from('category_group_photos').select('group_id, image_url').eq('category_id', categoryId),
    ])
    if (result.error) throw result.error
    if (groups.error) throw groups.error
    if (photos.error) throw photos.error
    if (!result.data.some(row => row.is_winner)) return []

    return groups.data.flatMap((group) => {
      const row = result.data.find(candidate => candidate.group_id === group.id)
      const photo = photos.data.find(candidate => candidate.group_id === group.id)
      if (!row || !photo?.image_url) return []
      return [{ id: group.id, name: group.name, image_url: photo.image_url, place: row.is_winner ? 1 : 2 } as RevealBand]
    })
  }

  /**
   * Best and worst moment of every queen across the closed runways of the active season: the runway where she got
   * the most / fewest points (votes rank queens per runway, so a look is voted through its runway). A draw goes to
   * the latest week. Queens are sorted by name; a queen with a single scored runway only has a best moment.
   */
  async function loadSeasonReview(): Promise<SeasonReviewQueen[]> {
    const { data: runways, error: runwaysError } = await supabase
      .from('runways')
      .select('id, week_number, seasons!inner(status)')
      .eq('seasons.status', 'active')
      .eq('status', 'closed')
      .order('week_number', { ascending: true })
    if (runwaysError) throw runwaysError
    if (!runways.length) return []

    const [rankings, looks] = await Promise.all([
      Promise.all(runways.map(async (runway) => {
        const { data: rows, error: rankingError } = await supabase.rpc('runway_ranking', { p_runway_id: runway.id })
        if (rankingError) throw rankingError
        return rows
      })),
      supabase
        .from('looks')
        .select('participant_id, image_url, participant:participants!looks_participant_id_fkey(name, drag_name), category:categories!looks_category_id_fkey!inner(runway_id)')
        .in('category.runway_id', runways.map(runway => runway.id))
        .order('created_at', { ascending: true }),
    ])
    if (looks.error) throw looks.error

    const queens = new Map<string, { name: string, moments: SeasonReviewLook[] }>()
    // Weeks in ascending order, so later ones come last
    runways.forEach((runway, position) => {
      for (const row of rankings[position]!) {
        // Her first look of the runway; without one there is nothing to show
        const look = looks.data.find(candidate => candidate.participant_id === row.participant_id && candidate.category.runway_id === runway.id)
        if (!look) continue
        const queen = queens.get(row.participant_id) ?? { name: look.participant.drag_name ?? look.participant.name, moments: [] }
        queen.moments.push({ url: look.image_url, weekNumber: runway.week_number, points: row.total_points })
        queens.set(row.participant_id, queen)
      }
    })

    return [...queens.entries()]
      .map(([id, { name, moments }]) => {
        // `>=` / `<=`: on a draw the later week replaces the earlier one
        const best = moments.reduce((top, moment) => (moment.points >= top.points ? moment : top))
        const worst = moments.reduce((low, moment) => (moment.points <= low.points ? moment : low))
        return { id, name, best, worst: worst.weekNumber === best.weekNumber ? null : worst }
      })
      .sort((a, b) => a.name.localeCompare(b.name, 'es'))
  }

  return { loadTopThree, loadWinners, loadBandResult, loadSeasonReview }
}
