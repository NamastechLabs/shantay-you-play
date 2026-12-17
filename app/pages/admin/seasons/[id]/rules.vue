<script setup lang="ts">
import type { Tables, TablesInsert } from '~/types/database.types'
import { DEFAULT_FINAL, DEFAULT_SEMIFINAL } from '~/utils/seasonRules'

/** Postgres unique_violation: two rules on the same week */
const UNIQUE_VIOLATION = '23505'
const SAME_WEEK_CONFLICT = 'La semifinal y la final no pueden ser la misma semana.'

type Rule = Pick<Tables<'season_rules'>, 'id' | 'kind' | 'week_number' | 'eliminated_count' | 'finalists_count' | 'finalists_source'>

interface Draft {
  weekNumber: number | null
  count: number | null
  source: FinalistsSource
}

const supabase = useSupabaseClient()
const snackbar = useSnackbar()
const { season } = useAdminSeason()

const { data: rules, refresh } = await useAsyncData(`admin-season-${season.value.id}-rules`, async () => {
  const { data, error } = await supabase
    .from('season_rules')
    .select('id, kind, week_number, eliminated_count, finalists_count, finalists_source')
    .eq('season_id', season.value.id)
  if (error) throw error
  return data
})

const KINDS: readonly SeasonRuleKind[] = ['semifinal', 'final']
const ruleOf = (kind: SeasonRuleKind): Rule | undefined => rules.value?.find(rule => rule.kind === kind)

function draftOf(kind: SeasonRuleKind): Draft {
  const rule = ruleOf(kind)
  if (rule) {
    return {
      weekNumber: rule.week_number,
      count: kind === 'semifinal' ? rule.eliminated_count : rule.finalists_count,
      source: rule.finalists_source ?? DEFAULT_FINAL.finalists_source,
    }
  }
  return kind === 'semifinal'
    ? { weekNumber: DEFAULT_SEMIFINAL.week_number, count: DEFAULT_SEMIFINAL.eliminated_count, source: DEFAULT_FINAL.finalists_source }
    : { weekNumber: DEFAULT_FINAL.week_number, count: DEFAULT_FINAL.finalists_count, source: DEFAULT_FINAL.finalists_source }
}

const drafts = reactive<Record<SeasonRuleKind, Draft>>({ semifinal: draftOf('semifinal'), final: draftOf('final') })
const saving = ref<SeasonRuleKind | null>(null)

const isValid = (kind: SeasonRuleKind): boolean => {
  const draft = drafts[kind]
  return typeof draft.weekNumber === 'number' && draft.weekNumber > 0 && typeof draft.count === 'number' && draft.count > 0
}

async function save(kind: SeasonRuleKind): Promise<void> {
  if (!isValid(kind) || saving.value) return
  const draft = drafts[kind]
  const common = { season_id: season.value.id, kind, week_number: draft.weekNumber as number }
  const row: TablesInsert<'season_rules'> = kind === 'semifinal'
    ? { ...common, eliminated_count: draft.count, finalists_count: null, finalists_source: null }
    : { ...common, finalists_count: draft.count, finalists_source: draft.source, eliminated_count: null }

  saving.value = kind
  try {
    const { error } = await supabase.from('season_rules').upsert(row, { onConflict: 'season_id,kind' })
    if (error) throw error.code === UNIQUE_VIOLATION ? new Error(SAME_WEEK_CONFLICT) : error
    await refresh()
    snackbar.success('Regla guardada.')
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    saving.value = null
  }
}

async function remove(kind: SeasonRuleKind): Promise<void> {
  const rule = ruleOf(kind)
  if (!rule || saving.value) return
  if (!window.confirm(`¿Quitar la regla de ${SEASON_RULE_KIND_LABELS[kind].toLowerCase()}?`)) return

  saving.value = kind
  try {
    const { error } = await supabase.from('season_rules').delete().eq('id', rule.id)
    if (error) throw error
    await refresh()
    drafts[kind] = draftOf(kind)
    snackbar.success('Regla eliminada.')
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    saving.value = null
  }
}
</script>

<template>
  <section class="section" aria-labelledby="season-rules-title">
    <div class="section-header">
      <h2 id="season-rules-title">
        Reglas especiales
      </h2>
    </div>

    <p class="hint">
      Define qué semanas son especiales. En la semifinal juegan todas y se elimina a las reinas que elijas
      al cerrarla; en la gran final solo compiten las finalistas y el resto participa con el look que quiera
      y vota. Las eliminadas y las finalistas se confirman en la página de cada pasarela.
    </p>

    <form
      v-for="kind in KINDS"
      :key="kind"
      class="card form"
      @submit.prevent="save(kind)"
    >
      <h3>{{ SEASON_RULE_KIND_LABELS[kind] }}</h3>
      <div class="field">
        <label :for="`rule-week-${kind}`" class="field__label">Semana</label>
        <input
          :id="`rule-week-${kind}`"
          v-model.number="drafts[kind].weekNumber"
          class="field__input"
          type="number"
          min="1"
          required
        >
      </div>
      <div class="field">
        <label :for="`rule-count-${kind}`" class="field__label">
          {{ kind === 'semifinal' ? 'Reinas eliminadas' : 'Finalistas' }}
        </label>
        <input
          :id="`rule-count-${kind}`"
          v-model.number="drafts[kind].count"
          class="field__input"
          type="number"
          min="1"
          required
        >
      </div>
      <div v-if="kind === 'final'" class="field">
        <label for="rule-source" class="field__label">Las finalistas se proponen según</label>
        <select id="rule-source" v-model="drafts.final.source" class="field__input">
          <option v-for="(label, value) in FINALISTS_SOURCE_LABELS" :key="value" :value="value">
            {{ label }}
          </option>
        </select>
      </div>
      <div class="form-actions">
        <button v-if="ruleOf(kind)" type="button" class="btn btn--danger" :disabled="saving !== null" @click="remove(kind)">
          Quitar regla
        </button>
        <button type="submit" class="btn btn--primary" :disabled="!isValid(kind) || saving !== null">
          {{ saving === kind ? 'Guardando…' : ruleOf(kind) ? 'Guardar cambios' : 'Activar regla' }}
        </button>
      </div>
    </form>
  </section>
</template>
