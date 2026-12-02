<script setup lang="ts">
/** Postgres unique_violation: a second active season */
const UNIQUE_VIOLATION = '23505'

const supabase = useSupabaseClient()
const snackbar = useSnackbar()
const { season, runwayCount, refresh } = useAdminSeason()

const name = ref(season.value.name)
/** Empty = no limit */
const totalRunways = ref<number | null>(season.value.total_runways)
const status = ref<SeasonStatus>(season.value.status)
const saving = ref(false)

const canSubmit = computed(() => name.value.trim().length > 0 && (typeof totalRunways.value !== 'number' || totalRunways.value > 0))

async function submit(): Promise<void> {
  if (!canSubmit.value || saving.value) return

  saving.value = true
  try {
    const { error } = await supabase
      .from('seasons')
      .update({
        name: name.value.trim(),
        // An emptied number input is '' (not null) in Vue
        total_runways: typeof totalRunways.value === 'number' ? totalRunways.value : null,
        status: status.value,
      })
      .eq('id', season.value.id)

    if (error) {
      if (error.code === UNIQUE_VIOLATION) throw new Error(SEASON_ACTIVE_CONFLICT)
      throw error
    }

    await refresh()
    snackbar.success('Temporada guardada')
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
  <section class="section" aria-labelledby="season-general-title">
    <div class="section-header">
      <h2 id="season-general-title">
        Información general
      </h2>
    </div>

    <p class="hint">
      {{ runwayCount }} {{ runwayCount === 1 ? 'pasarela' : 'pasarelas' }}
      {{ season.total_runways === null ? '(sin límite)' : `de ${season.total_runways}` }}.
      La temporada activa es la que ven las participantes en la página de inicio.
    </p>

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
      <div class="form-actions">
        <button type="submit" class="btn btn--primary" :disabled="!canSubmit || saving">
          {{ saving ? 'Guardando…' : 'Guardar cambios' }}
        </button>
      </div>
    </form>
  </section>
</template>
