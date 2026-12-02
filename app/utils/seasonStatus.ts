import type { Enums } from '~/types/database.types'

export type SeasonStatus = Enums<'season_status'>

export const SEASON_STATUSES: readonly SeasonStatus[] = ['draft', 'active', 'closed']

export const SEASON_STATUS_LABELS: Record<SeasonStatus, string> = {
  draft: 'Borrador',
  active: 'Activa',
  closed: 'Cerrada',
}

/** Shared badge modifier (`badge--*`) for each season status */
export const SEASON_STATUS_BADGES: Record<SeasonStatus, string> = {
  draft: 'badge--draft',
  active: 'badge--approved',
  closed: 'badge--closed',
}

/** Shown when a second season is activated (seasons_single_active_idx raises a unique violation) */
export const SEASON_ACTIVE_CONFLICT = 'Ya hay otra temporada activa. Ciérrala antes de activar esta.'
