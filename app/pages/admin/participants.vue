<script setup lang="ts">
import type { Enums, Tables } from '~/types/database.types'

definePageMeta({ middleware: 'jurado' })

type ParticipantRow = Pick<Tables<'participants'>, 'id' | 'user_id' | 'name' | 'drag_name' | 'email' | 'role'>
type Role = Enums<'participant_role'>

const ROLE_LABELS: Record<Role, string> = { concursante: 'Concursante', jurado: 'Jurado', invitado: 'Invitado especial' }

/** Postgres unique_violation: duplicate email or drag name */
const UNIQUE_VIOLATION = '23505'

const supabase = useSupabaseClient()
const { listParticipantFiles, removeFiles } = useParticipantFiles()

const { data: participants, error: loadError, refresh } = await useAsyncData(
  'admin-participants',
  async (): Promise<ParticipantRow[]> => {
    const { data, error } = await supabase
      .from('participants')
      .select('id, user_id, name, drag_name, email, role')
      .order('name', { ascending: true })

    if (error) throw error
    return data
  },
)

// --- Register / edit modal --------------------------------------------------
const modalOpen = ref(false)
/** The participant being edited; null while registering a new one */
const editing = ref<ParticipantRow | null>(null)

const name = ref('')
const email = ref('')
const dragName = ref('')
const role = ref<Role>('concursante')
const saving = ref(false)
const snackbar = useSnackbar()

const modalTitle = computed(() => (editing.value ? 'Editar participante' : 'Registrar participante'))
const canSubmit = computed(() => name.value.trim().length > 0 && (editing.value?.user_id != null || email.value.includes('@')))

function openCreate(): void {
  editing.value = null
  name.value = ''
  email.value = ''
  dragName.value = ''
  role.value = 'concursante'
  modalOpen.value = true
}

function openEdit(participant: ParticipantRow): void {
  editing.value = participant
  name.value = participant.name
  email.value = participant.email
  dragName.value = participant.drag_name ?? ''
  role.value = participant.role
  modalOpen.value = true
}

function uniqueViolationMessage(message: string): string {
  return message.includes('drag_name') ? 'Ese nombre drag ya está en uso' : 'Ya hay alguien registrado con ese correo'
}

async function submit(): Promise<void> {
  if (!canSubmit.value || saving.value) return

  saving.value = true
  try {
    const current = editing.value
    const { error } = current
      // Role is fixed once registered; the email can only change until the person signs in (enforced by a trigger)
      ? await supabase
        .from('participants')
        .update({
          name: name.value.trim(),
          drag_name: dragName.value.trim() || null,
          ...(current.user_id ? {} : { email: email.value.trim().toLowerCase() }),
        })
        .eq('id', current.id)
      : await supabase.from('participants').insert({
        name: name.value.trim(),
        // The database stores emails lowercase so first-login matching is exact
        email: email.value.trim().toLowerCase(),
        drag_name: dragName.value.trim() || null,
        role: role.value,
      })

    if (error) {
      if (error.code === UNIQUE_VIOLATION) throw new Error(uniqueViolationMessage(error.message))
      throw error
    }

    modalOpen.value = false
    await refresh()
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    saving.value = false
  }
}

// --- Promote a special guest to queen -------------------------------------
const promoting = ref(false)

async function promoteToContestant(participant: ParticipantRow): Promise<void> {
  const confirmed = window.confirm(
    `¿Pasar a ${participant.drag_name ?? participant.name} de invitada especial a concursante? Conservará sus invitaciones, sus looks de jurado y sus votos.`,
  )
  if (!confirmed || promoting.value) return

  promoting.value = true
  try {
    const { error } = await supabase.rpc('promote_guest_to_contestant', { p_participant_id: participant.id })
    if (error) throw error

    modalOpen.value = false
    await refresh()
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    promoting.value = false
  }
}

// --- Remove (only people who haven't signed in yet) -----------------------

async function removeParticipant(participant: ParticipantRow): Promise<void> {
  const confirmed = window.confirm(
    `¿Eliminar a ${participant.drag_name ?? participant.name}? También se borrarán sus looks.`,
  )
  if (!confirmed) return

  try {
    // The looks cascade with the row; list their files first so they can be removed from Storage
    const files = await listParticipantFiles(participant.id)

    const { data, error } = await supabase
      .from('participants')
      .delete()
      .eq('id', participant.id)
      .select('id')

    if (error) throw error
    if (!data.length) throw new Error('No se pudo eliminar: esa persona ya inició sesión')
    await removeFiles(files)
    modalOpen.value = false
    await refresh()
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
}
</script>

<template>
  <main class="page page--admin">
    <AppNav />
    <AppBreadcrumb
      :items="[{ label: 'Inicio', to: '/' }, { label: 'Participantes' }]"
    />

    <header class="page-header">
      <h1>Participantes</h1>
    </header>

    <section class="section" aria-labelledby="participants-title">
      <div class="section-header">
        <h2 id="participants-title">
          Registrados ({{ participants?.length ?? 0 }})
        </h2>
        <button type="button" class="btn btn--primary" @click="openCreate">
          + Registrar
        </button>
      </div>

      <p v-if="loadError" class="form-error" role="alert">
        {{ toErrorMessage(loadError) }}
      </p>

      <div v-if="participants?.length" class="table-card">
        <table class="table table--stack">
          <thead>
            <tr>
              <th scope="col">
                Participante
              </th>
              <th scope="col">
                Correo
              </th>
              <th scope="col">
                Rol
              </th>
              <th scope="col">
                Acceso
              </th>
            </tr>
          </thead>
          <tbody>
            <tr
              v-for="participant in participants"
              :key="participant.id"
              class="table__row--link"
              @click="openEdit(participant)"
            >
              <td>
                <span class="table__stack">
                  <button type="button" class="table__link" @click.stop="openEdit(participant)">
                    {{ participant.drag_name ?? participant.name }}
                  </button>
                  <span v-if="participant.drag_name" class="muted">{{ participant.name }}</span>
                </span>
              </td>
              <td>{{ participant.email }}</td>
              <td>
                <span class="badge badge--draft">{{ ROLE_LABELS[participant.role] }}</span>
              </td>
              <td>
                <span class="badge" :class="participant.user_id ? 'badge--approved' : 'badge--pending'">
                  {{ participant.user_id ? 'Ya inició sesión' : 'Pendiente' }}
                </span>
              </td>
            </tr>
          </tbody>
        </table>
      </div>
      <p v-else-if="!loadError" class="empty">
        Aún no hay participantes.
      </p>
    </section>

    <AppModal :open="modalOpen" :title="modalTitle" @close="modalOpen = false">
      <p v-if="!editing" class="hint">
        Cuando esta persona inicie sesión con Google o Microsoft usando este correo, quedará vinculada automáticamente.
      </p>
      <p v-else-if="editing.user_id" class="hint">
        Esta persona ya inició sesión: el correo no se puede cambiar.
      </p>
      <p v-else class="hint">
        Mientras no inicie sesión puedes corregir el correo.
      </p>

      <form class="form" @submit.prevent="submit">
        <div class="field">
          <label for="participant-name" class="field__label">Nombre</label>
          <input
            id="participant-name"
            v-model="name"
            class="field__input"
            type="text"
            maxlength="100"
            required
            placeholder="Nombre real"
          >
        </div>
        <div class="field">
          <label for="participant-email" class="field__label">Correo (el de su cuenta de Google o Microsoft)</label>
          <input
            id="participant-email"
            v-model="email"
            class="field__input"
            type="email"
            required
            autocomplete="off"
            :disabled="editing?.user_id != null"
            placeholder="persona@gmail.com"
          >
        </div>
        <div class="field">
          <label for="participant-drag-name" class="field__label">Nombre drag (opcional)</label>
          <input
            id="participant-drag-name"
            v-model="dragName"
            class="field__input"
            type="text"
            minlength="2"
            maxlength="50"
            placeholder="Si lo dejas vacío, se lo pediremos al entrar"
          >
        </div>
        <div class="field">
          <label for="participant-role" class="field__label">Rol</label>
          <select id="participant-role" v-model="role" class="field__input" :disabled="editing !== null">
            <option v-for="(label, value) in ROLE_LABELS" :key="value" :value="value">
              {{ label }}
            </option>
          </select>
        </div>

        <div v-if="editing?.role === 'invitado'" class="field">
          <p class="hint">
            Si ya es parte de las concursantes, puedes cambiar su rol. Conserva sus invitaciones, sus looks de jurado y sus votos.
          </p>
          <button
            type="button"
            class="btn btn--secondary btn--block"
            :disabled="promoting"
            @click="promoteToContestant(editing)"
          >
            {{ promoting ? 'Cambiando…' : 'Pasar de invitada especial a concursante' }}
          </button>
        </div>

        <div class="form-actions">
          <button
            v-if="editing && !editing.user_id"
            type="button"
            class="btn btn--danger form-actions__spacer"
            @click="removeParticipant(editing)"
          >
            Eliminar
          </button>
          <button type="button" class="btn btn--ghost" @click="modalOpen = false">
            Cancelar
          </button>
          <button type="submit" class="btn btn--primary" :disabled="!canSubmit || saving">
            <template v-if="saving">
              {{ editing ? 'Guardando…' : 'Registrando…' }}
            </template>
            <template v-else>
              {{ editing ? 'Guardar cambios' : 'Registrar' }}
            </template>
          </button>
        </div>
      </form>
    </AppModal>
  </main>
</template>
