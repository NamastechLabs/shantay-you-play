<script setup lang="ts">
import type { Tables } from '~/types/database.types'

definePageMeta({ middleware: 'jurado' })

type RunwaySummary = Pick<Tables<'runways'>, 'id' | 'week_number' | 'runway_date' | 'status'> & {
  categories: Pick<Tables<'categories'>, 'id' | 'title'>[]
}

/** Postgres unique_violation, raised by runways_season_week_key */
const UNIQUE_VIOLATION = '23505'

const supabase = useSupabaseClient()

const TABS = [
  { id: 'weeks', label: 'Semanas' },
  { id: 'intro', label: 'Vídeo de intro' },
] as const
const tab = ref<(typeof TABS)[number]['id']>('weeks')

type SeasonOption = Pick<Tables<'seasons'>, 'id' | 'name' | 'status' | 'total_runways'>

const { data: seasons } = await useAsyncData('admin-runways-seasons', async (): Promise<SeasonOption[]> => {
  const { data, error } = await supabase
    .from('seasons')
    .select('id, name, status, total_runways')
    .order('created_at', { ascending: false })

  if (error) throw error
  return data
})

// The active season by default, otherwise the latest one
const seasonId = ref<string>((seasons.value?.find(season => season.status === 'active') ?? seasons.value?.[0])?.id ?? '')
const season = computed(() => seasons.value?.find(option => option.id === seasonId.value) ?? null)

const { data: runways, error: loadError, refresh } = await useAsyncData(
  'admin-runways',
  async (): Promise<RunwaySummary[]> => {
    if (!seasonId.value) return []

    const { data, error } = await supabase
      .from('runways')
      .select('id, week_number, runway_date, status, categories(id, title)')
      .eq('season_id', seasonId.value)
      .order('week_number', { ascending: false })
      .order('created_at', { referencedTable: 'categories', ascending: true })

    if (error) throw error
    return data
  },
  { watch: [seasonId] },
)

const seasonFull = computed(() => season.value?.total_runways != null && (runways.value?.length ?? 0) >= season.value.total_runways)

const nextWeek = computed(() => (runways.value?.[0]?.week_number ?? 0) + 1)
const now = (): string => toDatetimeLocal(new Date().toISOString())

const weekNumber = ref<number>(nextWeek.value)
const runwayDate = ref(now())
const saving = ref(false)
const snackbar = useSnackbar()
const modalOpen = ref(false)

const canCreate = computed(() => seasonId.value !== '' && !seasonFull.value && weekNumber.value > 0 && runwayDate.value !== '')

function openModal(): void {
  weekNumber.value = nextWeek.value
  runwayDate.value = now()
  modalOpen.value = true
}

function openRunway(id: string): void {
  void navigateTo(`/admin/runways/${id}`)
}

async function createRunway(): Promise<void> {
  if (!canCreate.value || saving.value) return

  saving.value = true
  try {
    const { data, error } = await supabase
      .from('runways')
      .insert({ season_id: seasonId.value, week_number: weekNumber.value, runway_date: fromDatetimeLocal(runwayDate.value) })
      .select('id')
      .single()

    if (error) {
      if (error.code === UNIQUE_VIOLATION) throw new Error(`La semana ${weekNumber.value} ya existe`)
      throw error
    }
    await navigateTo(`/admin/runways/${data.id}`)
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    saving.value = false
  }
}
</script>

<template>
  <main class="page page--admin">
    <AppNav />
    <AppBreadcrumb :items="[{ label: 'Inicio', to: '/' }, { label: 'Pasarelas' }]" />

    <header class="page-header">
      <div class="page-header__titles">
        <h1>Pasarelas</h1>
        <p class="hint">
          Gestiona las semanas de cada temporada y el vídeo de introducción de tu pasarela.
        </p>
      </div>
    </header>

    <div v-if="seasons?.length" class="field">
      <label for="runways-season" class="field__label">Temporada</label>
      <select id="runways-season" v-model="seasonId" class="field__input">
        <option v-for="option in seasons" :key="option.id" :value="option.id">
          {{ option.name }} · {{ SEASON_STATUS_LABELS[option.status] }}
        </option>
      </select>
    </div>

    <div class="tabs" role="tablist" aria-label="Secciones del panel">
      <button
        v-for="item in TABS"
        :id="`admin-tab-${item.id}`"
        :key="item.id"
        type="button"
        role="tab"
        class="tabs__tab"
        :class="{ 'tabs__tab--active': tab === item.id }"
        :aria-selected="tab === item.id"
        :aria-controls="`admin-panel-${item.id}`"
        :tabindex="tab === item.id ? 0 : -1"
        @click="tab = item.id"
      >
        {{ item.label }}
        <span v-if="item.id === 'weeks' && runways" class="tabs__count">{{ runways.length }}</span>
      </button>
    </div>

    <section
      v-show="tab === 'weeks'"
      id="admin-panel-weeks"
      class="section"
      role="tabpanel"
      aria-labelledby="admin-tab-weeks"
    >
      <div class="section-header">
        <h2 id="runways-title">
          Semanas
        </h2>
        <button type="button" class="btn btn--primary" :disabled="!seasonId || seasonFull" @click="openModal">
          + Nueva pasarela
        </button>
      </div>

      <p v-if="seasonFull" class="hint">
        Esta temporada ya tiene sus {{ season?.total_runways }} pasarelas.
      </p>
      <p v-if="!seasons?.length" class="hint">
        Aún no hay temporadas. Crea una en <NuxtLink to="/admin/seasons" class="link">Temporadas</NuxtLink>.
      </p>

      <p v-if="loadError" class="form-error" role="alert">
        {{ toErrorMessage(loadError) }}
        <button type="button" class="btn btn--ghost" @click="refresh()">
          Reintentar
        </button>
      </p>
      <div v-else-if="runways?.length" class="table-card">
        <table class="table table--stack">
          <thead>
            <tr>
              <th scope="col">
                Semana
              </th>
              <th scope="col">
                Temática
              </th>
              <th scope="col">
                Fecha
              </th>
              <th scope="col">
                Estado
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="runway in runways"
              :key="runway.id"
              class="table__row--link"
              @click="openRunway(runway.id)"
            >
              <td>
                <NuxtLink :to="`/admin/runways/${runway.id}`" class="table__link">
                  Semana {{ runway.week_number }}
                </NuxtLink>
              </td>
              <td>{{ runway.categories.length ? runwayTitle(runway.categories) : 'Sin categorías' }}</td>
              <td>
                <span class="table__stack">
                  <span>{{ formatRunwayDay(runway.runway_date) }}</span>
                  <span class="muted">{{ formatRunwayTime(runway.runway_date) }}</span>
                </span>
              </td>
              <td>
                <StatusBadge :status="runway.status" />
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <p v-else class="empty">
        Aún no hay pasarelas en esta temporada.
      </p>
    </section>

    <div
      v-if="tab === 'intro'"
      id="admin-panel-intro"
      role="tabpanel"
      aria-labelledby="admin-tab-intro"
    >
      <AdminIntroVideo />
    </div>

    <AppModal :open="modalOpen" title="Nueva pasarela" @close="modalOpen = false">
      <form class="form" @submit.prevent="createRunway">
        <div class="field">
          <label for="runway-week" class="field__label">Semana</label>
          <input id="runway-week" v-model.number="weekNumber" class="field__input" type="number" min="1" required>
        </div>
        <div class="field">
          <label for="runway-date" class="field__label">Fecha y hora de la pasarela</label>
          <input id="runway-date" v-model="runwayDate" class="field__input" type="datetime-local" required>
        </div>
        <p class="hint">
          Después podrás añadir una o varias categorías a la semana.
        </p>
        <div class="form-actions">
          <button type="button" class="btn btn--ghost" @click="modalOpen = false">
            Cancelar
          </button>
          <button type="submit" class="btn btn--primary" :disabled="!canCreate || saving">
            {{ saving ? 'Creando…' : 'Crear pasarela' }}
          </button>
        </div>
      </form>
    </AppModal>
  </main>
</template>
