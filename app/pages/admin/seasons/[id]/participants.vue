<script setup lang="ts">
import type { Tables } from '~/types/database.types'

type Person = Pick<Tables<'participants'>, 'id' | 'name' | 'drag_name' | 'email'>

const supabase = useSupabaseClient()
const snackbar = useSnackbar()
const { season } = useAdminSeason()
const seasonId = season.value.id

const { data, error: loadError, refresh } = await useAsyncData(`admin-season-${seasonId}-participants`, async () => {
  const [contestants, members] = await Promise.all([
    supabase.from('participants').select('id, name, drag_name, email').eq('role', 'concursante').order('name', { ascending: true }),
    supabase.from('season_participants').select('participant_id').eq('season_id', seasonId),
  ])
  if (contestants.error) throw contestants.error
  if (members.error) throw members.error

  return {
    contestants: contestants.data as Person[],
    memberIds: members.data.map(member => member.participant_id),
  }
})

const inSeason = computed(() => data.value?.contestants.filter(person => data.value!.memberIds.includes(person.id)) ?? [])
const available = computed(() => data.value?.contestants.filter(person => !data.value!.memberIds.includes(person.id)) ?? [])

const modalOpen = ref(false)
const busyId = ref<string | null>(null)
const addingAll = ref(false)

function label(person: Person): string {
  return person.drag_name ?? person.name
}

async function add(person: Person): Promise<void> {
  if (busyId.value) return
  busyId.value = person.id
  try {
    const { error } = await supabase.from('season_participants').insert({ season_id: seasonId, participant_id: person.id })
    if (error) throw error
    await refresh()
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    busyId.value = null
  }
}

async function addAll(): Promise<void> {
  if (addingAll.value || !available.value.length) return
  addingAll.value = true
  try {
    const { error } = await supabase
      .from('season_participants')
      .insert(available.value.map(person => ({ season_id: seasonId, participant_id: person.id })))
    if (error) throw error
    await refresh()
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    addingAll.value = false
  }
}

async function remove(person: Person): Promise<void> {
  if (busyId.value) return
  if (!window.confirm(`¿Quitar a ${label(person)} de esta temporada? Sus looks y votos anteriores no se borran.`)) return

  busyId.value = person.id
  try {
    const { error } = await supabase
      .from('season_participants')
      .delete()
      .eq('season_id', seasonId)
      .eq('participant_id', person.id)
    if (error) throw error
    await refresh()
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    busyId.value = null
  }
}
</script>

<template>
  <div>
    <p class="hint">
      Solo las participantes de la temporada pueden subir looks y votar en sus pasarelas. El directorio general está en
      <NuxtLink to="/admin/participants" class="link">Participantes</NuxtLink>.
    </p>

    <p v-if="loadError" class="form-error" role="alert">
      {{ toErrorMessage(loadError) }}
    </p>

    <section class="section" aria-labelledby="season-members-title">
      <div class="section-header">
        <h2 id="season-members-title">
          {{ inSeason.length }} {{ inSeason.length === 1 ? 'reina' : 'reinas' }} en la temporada
        </h2>
        <button type="button" class="btn btn--primary" @click="modalOpen = true">
          + Añadir
        </button>
      </div>
      <div v-if="inSeason.length" class="table-card">
        <table class="table table--stack">
          <thead>
            <tr>
              <th scope="col">
                Reina
              </th>
              <th scope="col">
                Nombre
              </th>
              <th scope="col">
                Correo
              </th>
              <th scope="col">
                <span class="sr-only">Acciones</span>
              </th>
            </tr>
          </thead>
          <tbody>
            <tr v-for="person in inSeason" :key="person.id">
              <td>
                <strong>{{ label(person) }}</strong>
              </td>
              <td>{{ person.name }}</td>
              <td>{{ person.email }}</td>
              <td>
                <button type="button" class="btn btn--ghost" :disabled="busyId === person.id" @click="remove(person)">
                  Quitar
                </button>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <p v-else class="empty">
        Aún no hay participantes en esta temporada.
      </p>
    </section>

    <AppModal :open="modalOpen" title="Añadir participantes" @close="modalOpen = false">
      <ul v-if="available.length" class="row-list">
        <li v-for="person in available" :key="person.id" class="row">
          <div class="row__main">
            <strong class="row__title">{{ label(person) }}</strong>
            <span v-if="person.drag_name" class="hint">{{ person.name }}</span>
          </div>
          <div class="row__aside">
            <button type="button" class="btn btn--primary" :disabled="busyId === person.id || addingAll" @click="add(person)">
              Añadir
            </button>
          </div>
        </li>
      </ul>
      <p v-else class="empty">
        Todas las concursantes registradas ya están en la temporada.
      </p>
      <div class="form-actions">
        <button
          v-if="available.length > 1"
          type="button"
          class="btn btn--secondary form-actions__spacer"
          :disabled="addingAll"
          @click="addAll"
        >
          {{ addingAll ? 'Añadiendo…' : 'Añadir a todas' }}
        </button>
        <button type="button" class="btn btn--ghost" @click="modalOpen = false">
          Cerrar
        </button>
      </div>
    </AppModal>
  </div>
</template>
