<script setup lang="ts">
import type { AdminRunway } from '~/composables/useAdminRunway'

/**
 * Semi-final / final of a runway (DRG-33): proposes the queens to eliminate or the
 * finalists from the season rule and the rankings, and saves what the judge confirms.
 */
const props = defineProps<{ runway: AdminRunway }>()

interface Candidate {
  id: string
  name: string
  /** Points in the ranking used for the proposal (0 when she got none) */
  points: number
  /** 1-based; null when she is not in the ranking */
  place: number | null
}

const supabase = useSupabaseClient()
const snackbar = useSnackbar()

const { data, refresh } = await useAsyncData(`admin-runway-${props.runway.id}-special`, async () => {
  const rule = await supabase
    .from('season_rules')
    .select('kind, week_number, eliminated_count, finalists_count, finalists_source')
    .eq('season_id', props.runway.season_id)
    .eq('week_number', props.runway.week_number)
    .maybeSingle()
  if (rule.error) throw rule.error
  if (!rule.data) return null

  const [members, eliminations, finalists, runways] = await Promise.all([
    supabase
      .from('season_participants')
      .select('participant:participants!season_participants_participant_id_fkey(id, name, drag_name, role)')
      .eq('season_id', props.runway.season_id),
    supabase.from('season_eliminations').select('participant_id, runway_id').eq('season_id', props.runway.season_id),
    supabase.from('runway_finalists').select('participant_id').eq('runway_id', props.runway.id),
    supabase.from('runways').select('id, week_number').eq('season_id', props.runway.season_id).order('week_number'),
  ])
  if (members.error) throw members.error
  if (eliminations.error) throw eliminations.error
  if (finalists.error) throw finalists.error
  if (runways.error) throw runways.error

  const queens = members.data.flatMap(row => (row.participant && row.participant.role === 'concursante' ? [row.participant] : []))

  // Rankings only come back for closed runways
  async function pointsOf(runwayId: string): Promise<Map<string, number>> {
    const { data: ranking, error } = await supabase.rpc('runway_ranking', { p_runway_id: runwayId })
    if (error) throw error
    return new Map(ranking.map(row => [row.participant_id, row.total_points]))
  }

  const previous = runways.data.filter(other => other.week_number < props.runway.week_number)
  let scores = new Map<string, number>()
  if (rule.data.kind === 'semifinal') {
    scores = await pointsOf(props.runway.id)
  }
  else if (rule.data.finalists_source === 'season_points') {
    for (const other of await Promise.all(previous.map(item => pointsOf(item.id)))) {
      for (const [id, points] of other) scores.set(id, (scores.get(id) ?? 0) + points)
    }
  }
  else {
    const last = previous.at(-1)
    scores = last ? await pointsOf(last.id) : new Map()
  }

  return {
    rule: rule.data,
    queens,
    scores,
    eliminations: eliminations.data,
    finalistIds: finalists.data.map(row => row.participant_id),
  }
})

const rule = computed(() => data.value?.rule ?? null)
const isSemifinal = computed(() => rule.value?.kind === 'semifinal')
const required = computed(() => (isSemifinal.value ? rule.value?.eliminated_count : rule.value?.finalists_count) ?? 0)

/** Eliminated in an EARLIER runway: out of the final's proposal */
const eliminatedBefore = computed(() => new Set(
  data.value?.eliminations.filter(row => row.runway_id !== props.runway.id).map(row => row.participant_id),
))
const eliminatedHere = computed(() => data.value?.eliminations.filter(row => row.runway_id === props.runway.id).map(row => row.participant_id) ?? [])
const savedIds = computed(() => (isSemifinal.value ? eliminatedHere.value : data.value?.finalistIds ?? []))

/** Ranked queens first (best to worst), then the ones without points */
const candidates = computed<Candidate[]>(() => {
  const scores = data.value?.scores ?? new Map<string, number>()
  const pool = (data.value?.queens ?? []).filter(queen => !eliminatedBefore.value.has(queen.id))
  const sorted = pool
    .map(queen => ({ id: queen.id, name: queen.drag_name ?? queen.name, points: scores.get(queen.id) ?? 0, ranked: scores.has(queen.id) }))
    .sort((a, b) => b.points - a.points || a.name.localeCompare(b.name, 'es'))
  return sorted.map((queen, index) => ({ id: queen.id, name: queen.name, points: queen.points, place: queen.ranked ? index + 1 : null }))
})

const hasRanking = computed(() => (data.value?.scores.size ?? 0) > 0)
const selected = ref<string[]>([])

/** Saved choice, or the proposal: the worst queens for the semi-final, the best for the final */
function resetSelection(): void {
  if (savedIds.value.length) {
    selected.value = [...savedIds.value]
    return
  }
  if (!hasRanking.value) {
    selected.value = []
    return
  }
  const ids = candidates.value.map(candidate => candidate.id)
  selected.value = isSemifinal.value ? ids.slice(-required.value) : ids.slice(0, required.value)
}
watch(data, resetSelection, { immediate: true })

const canSave = computed(() => selected.value.length === required.value)
const saving = ref(false)

function toggle(id: string): void {
  selected.value = selected.value.includes(id) ? selected.value.filter(other => other !== id) : [...selected.value, id]
}

async function save(): Promise<void> {
  if (!canSave.value || saving.value) return
  saving.value = true
  try {
    if (isSemifinal.value) {
      const removed = await supabase.from('season_eliminations').delete().eq('runway_id', props.runway.id)
      if (removed.error) throw removed.error
      const { error } = await supabase.from('season_eliminations').insert(
        selected.value.map(participantId => ({ season_id: props.runway.season_id, participant_id: participantId, runway_id: props.runway.id })),
      )
      if (error) throw error
    }
    else {
      const removed = await supabase.from('runway_finalists').delete().eq('runway_id', props.runway.id)
      if (removed.error) throw removed.error
      const { error } = await supabase.from('runway_finalists').insert(
        selected.value.map(participantId => ({ runway_id: props.runway.id, participant_id: participantId })),
      )
      if (error) throw error
    }
    await refresh()
    snackbar.success(isSemifinal.value ? 'Eliminadas guardadas.' : 'Finalistas guardadas.')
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
  <section v-if="rule" class="section" aria-labelledby="special-title">
    <div class="section-header">
      <h2 id="special-title">
        {{ SEASON_RULE_KIND_LABELS[rule.kind] }}
      </h2>
    </div>

    <p v-if="isSemifinal" class="hint">
      Juegan todas las reinas. Al cerrar la pasarela, confirma las {{ required }} reinas eliminadas:
      se proponen las últimas de la clasificación. Las eliminadas siguen votando y subiendo looks.
    </p>
    <p v-else class="hint">
      Solo compiten {{ required }} finalistas ({{ FINALISTS_SOURCE_LABELS[rule.finalists_source ?? 'last_runway'].toLowerCase() }}).
      Confírmalas antes de abrir el Werk Room y crea una categoría «Solo las finalistas» y otra «Resto de reinas»
      en la pestaña Categorías. Las finalistas no votan en su final.
    </p>

    <p v-if="!hasRanking && !savedIds.length" class="empty">
      {{ isSemifinal ? 'La clasificación estará disponible cuando la pasarela esté cerrada.' : 'Aún no hay una clasificación previa: elige las finalistas a mano.' }}
    </p>

    <form class="card form" @submit.prevent="save">
      <ul class="row-list">
        <li v-for="candidate in candidates" :key="candidate.id" class="row">
          <label class="check">
            <input type="checkbox" :checked="selected.includes(candidate.id)" @change="toggle(candidate.id)">
            <span>
              <template v-if="candidate.place">{{ candidate.place }}. </template>{{ candidate.name }}
              <small v-if="candidate.place"> · {{ candidate.points }} pts</small>
            </span>
          </label>
        </li>
      </ul>
      <p class="hint" role="status">
        {{ selected.length }} de {{ required }} seleccionadas.
      </p>
      <div class="form-actions">
        <button type="button" class="btn btn--ghost" :disabled="saving" @click="resetSelection">
          Restablecer propuesta
        </button>
        <button type="submit" class="btn btn--primary" :disabled="!canSave || saving">
          {{ saving ? 'Guardando…' : isSemifinal ? 'Confirmar eliminadas' : 'Confirmar finalistas' }}
        </button>
      </div>
    </form>
  </section>
</template>
