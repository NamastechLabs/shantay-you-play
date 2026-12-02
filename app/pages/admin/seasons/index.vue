<script setup lang="ts">
import type { Tables } from '~/types/database.types'

definePageMeta({ middleware: 'jurado' })

type SeasonRow = Pick<Tables<'seasons'>, 'id' | 'name' | 'total_runways' | 'status'> & {
  runways: { count: number }[]
  season_participants: { count: number }[]
}

/** Postgres unique_violation: a second active season */
const UNIQUE_VIOLATION = '23505'

const supabase = useSupabaseClient()
const snackbar = useSnackbar()

const { data: seasons, error: loadError } = await useAsyncData(
  'admin-seasons',
  async (): Promise<SeasonRow[]> => {
    const { data, error } = await supabase
      .from('seasons')
      .select('id, name, total_runways, status, runways(count), season_participants(count)')
      .order('created_at', { ascending: false })

    if (error) throw error
    return data
  },
)

// --- Create modal (editing happens on the season page) ---------------------
const modalOpen = ref(false)

const name = ref('')
/** Empty = no limit */
const totalRunways = ref<number | null>(null)
const status = ref<SeasonStatus>('draft')
const saving = ref(false)

const canSubmit = computed(() => name.value.trim().length > 0 && (typeof totalRunways.value !== 'number' || totalRunways.value > 0))

function runwayCount(season: SeasonRow): number {
  return season.runways[0]?.count ?? 0
}

function participantCount(season: SeasonRow): number {
  return season.season_participants[0]?.count ?? 0
}

function openCreate(): void {
  name.value = ''
  totalRunways.value = null
  status.value = 'draft'
  modalOpen.value = true
}

function openSeason(id: string): void {
  void navigateTo(`/admin/seasons/${id}`)
}

async function submit(): Promise<void> {
  if (!canSubmit.value || saving.value) return

  saving.value = true
  try {
    const { data, error } = await supabase
      .from('seasons')
      .insert({
        name: name.value.trim(),
        // An emptied number input is '' (not null) in Vue
        total_runways: typeof totalRunways.value === 'number' ? totalRunways.value : null,
        status: status.value,
      })
      .select('id')
      .single()

    if (error) {
      if (error.code === UNIQUE_VIOLATION) throw new Error(SEASON_ACTIVE_CONFLICT)
      throw error
    }

    await navigateTo(`/admin/seasons/${data.id}`)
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
    <AppBreadcrumb
      :items="[{ label: 'Inicio', to: '/' }, { label: 'Temporadas' }]"
    />

    <header class="page-header">
      <div class="page-header__titles">
        <h1>Temporadas</h1>
        <p class="hint">
          Una temporada agrupa pasarelas y tiene sus propias participantes. Solo puede haber una activa a la vez.
        </p>
      </div>
    </header>

    <section class="section" aria-labelledby="seasons-title">
      <div class="section-header">
        <h2 id="seasons-title">
          Temporadas ({{ seasons?.length ?? 0 }})
        </h2>
        <button type="button" class="btn btn--primary" @click="openCreate">
          + Nueva temporada
        </button>
      </div>

      <p v-if="loadError" class="form-error" role="alert">
        {{ toErrorMessage(loadError) }}
      </p>

      <div v-if="seasons?.length" class="table-card">
        <table class="table table--stack">
          <thead>
            <tr>
              <th scope="col">
                Temporada
              </th>
              <th scope="col">
                Pasarelas
              </th>
              <th scope="col">
                Participantes
              </th>
              <th scope="col">
                Estado
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="season in seasons"
              :key="season.id"
              class="table__row--link"
              @click="openSeason(season.id)"
            >
              <td>
                <NuxtLink :to="`/admin/seasons/${season.id}`" class="table__link">
                  {{ season.name }}
                </NuxtLink>
              </td>
              <td>{{ runwayCount(season) }}{{ season.total_runways === null ? ` ${runwayCount(season) === 1 ? 'pasarela' : 'pasarelas'} (sin límite)` : ` de ${season.total_runways} pasarelas` }}</td>
              <td>{{ participantCount(season) }} {{ participantCount(season) === 1 ? 'reina' : 'reinas' }}</td>
              <td>
                <span class="badge" :class="SEASON_STATUS_BADGES[season.status]">{{ SEASON_STATUS_LABELS[season.status] }}</span>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <p v-else-if="!loadError" class="empty">
        Aún no hay temporadas.
      </p>
    </section>

    <AppModal :open="modalOpen" title="Nueva temporada" @close="modalOpen = false">
      <form class="form" @submit.prevent="submit">
        <div class="field">
          <label for="season-name" class="field__label">Nombre</label>
          <input
            id="season-name"
            v-model="name"
            class="field__input"
            type="text"
            maxlength="100"
            required
            placeholder="Temporada 2"
          >
        </div>
        <div class="field">
          <label for="season-total" class="field__label">Total de pasarelas (opcional)</label>
          <input
            id="season-total"
            v-model.number="totalRunways"
            class="field__input"
            type="number"
            min="1"
            placeholder="Sin límite"
          >
        </div>
        <div class="field">
          <label for="season-status" class="field__label">Estado</label>
          <select id="season-status" v-model="status" class="field__input">
            <option v-for="value in SEASON_STATUSES" :key="value" :value="value">
              {{ SEASON_STATUS_LABELS[value] }}
            </option>
          </select>
        </div>
        <p class="hint">
          Después podrás editarla y añadir sus participantes.
        </p>
        <div class="form-actions">
          <button type="button" class="btn btn--ghost" @click="modalOpen = false">
            Cancelar
          </button>
          <button type="submit" class="btn btn--primary" :disabled="!canSubmit || saving">
            {{ saving ? 'Creando…' : 'Crear temporada' }}
          </button>
        </div>
      </form>
    </AppModal>
  </main>
</template>
