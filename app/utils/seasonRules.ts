import type { Enums } from '~/types/database.types'

export type SeasonRuleKind = Enums<'season_rule_kind'>
export type FinalistsSource = Enums<'finalists_source'>
export type CategoryAudience = Enums<'category_audience'>

export const SEASON_RULE_KIND_LABELS: Record<SeasonRuleKind, string> = {
  semifinal: 'Semifinal',
  final: 'Gran final',
}

export const FINALISTS_SOURCE_LABELS: Record<FinalistsSource, string> = {
  last_runway: 'Clasificación de la última pasarela',
  season_points: 'Puntos acumulados de la temporada',
}

export const CATEGORY_AUDIENCES: readonly CategoryAudience[] = ['everyone', 'finalists', 'non_finalists']

export const CATEGORY_AUDIENCE_LABELS: Record<CategoryAudience, string> = {
  everyone: 'Todas las reinas',
  finalists: 'Solo las finalistas',
  non_finalists: 'Resto de reinas (fuera de competición)',
}

/** Defaults when a judge adds a rule: day 13 semi-final (4 eliminated), day 20 final (Top 3) */
export const DEFAULT_SEMIFINAL = { week_number: 13, eliminated_count: 4 } as const
export const DEFAULT_FINAL = { week_number: 20, finalists_count: 3, finalists_source: 'last_runway' } as const

/** Special kind of a runway (semi-final / final) from the rules of its season, or null for a regular week */
export function specialRunwayKind(
  season: { season_rules: { kind: SeasonRuleKind, week_number: number }[] } | null | undefined,
  weekNumber: number,
): SeasonRuleKind | null {
  return season?.season_rules.find(rule => rule.week_number === weekNumber)?.kind ?? null
}

/**
 * Whether a category is open to someone. Finalists walk `everyone` and `finalists` categories; everybody else
 * (the other queens and the jury) walks `everyone` and `non_finalists`. For queens, `non_finalists` categories
 * stay closed until the finalists are confirmed, because nobody knows yet who is "the rest".
 */
export function isCategoryOpenTo(
  audience: CategoryAudience,
  who: { isFinalist: boolean, hasFinalists: boolean, isJury?: boolean },
): boolean {
  if (audience === 'everyone') return true
  if (audience === 'finalists') return who.isFinalist
  return !who.isFinalist && (who.hasFinalists || !!who.isJury)
}

/** From the runway stage on, the competition is only the categories the finalists walk */
export function competingCategories<T extends { audience: CategoryAudience }>(categories: T[]): T[] {
  return categories.filter(category => category.audience !== 'non_finalists')
}

/** The categories of a runway the viewer walks (see `isCategoryOpenTo`) */
export function categoriesForViewer<T extends { audience: CategoryAudience }>(
  categories: T[],
  finalistIds: readonly string[],
  viewerId: string | null | undefined,
  isJury = false,
): T[] {
  const who = { isFinalist: !!viewerId && finalistIds.includes(viewerId), hasFinalists: finalistIds.length > 0, isJury }
  return categories.filter(category => isCategoryOpenTo(category.audience, who))
}
