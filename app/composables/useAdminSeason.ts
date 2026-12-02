import type { ComputedRef, InjectionKey } from 'vue'
import type { Tables } from '~/types/database.types'

export type AdminSeason = Pick<Tables<'seasons'>, 'id' | 'name' | 'total_runways' | 'status'>

export interface AdminSeasonContext {
  season: ComputedRef<AdminSeason>
  /** Runways the season has so far */
  runwayCount: ComputedRef<number>
  refresh: () => Promise<void>
}

const adminSeasonKey: InjectionKey<AdminSeasonContext> = Symbol('admin-season')

/** Called by the season layout page (`admin/seasons/[id].vue`) to share its data with the section pages. */
export function provideAdminSeason(context: AdminSeasonContext): void {
  provide(adminSeasonKey, context)
}

/** The season being edited, loaded once by the layout page. */
export function useAdminSeason(): AdminSeasonContext {
  const context = inject(adminSeasonKey)
  if (!context) throw new Error('useAdminSeason() must be used inside admin/seasons/[id]')
  return context
}
