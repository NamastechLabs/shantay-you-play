<script setup lang="ts">
import type { Tables } from '~/types/database.types'

type Person = Pick<Tables<'participants'>, 'id' | 'name' | 'drag_name'>
type QueenLook = Pick<Tables<'looks'>, 'id' | 'category_id' | 'participant_id' | 'intro'> & LookImages
type GroupSummary = Pick<Tables<'category_groups'>, 'id' | 'category_id' | 'position' | 'name'>
type JuryLookSummary = Pick<Tables<'jury_looks'>, 'id' | 'category_id' | 'participant_id' | 'intro'> & LookImages

const supabase = useSupabaseClient()
const { runway, categories, refresh: refreshRunway } = useAdminRunway()

const { data, error: loadError, refresh } = await useAsyncData(`admin-runway-${runway.value.id}-looks`, async () => {
  const categoryIds = categories.value.map(category => category.id)
  const [contestants, looks, judges, invitations, juryLooks, groups, groupPhotos, finalists] = await Promise.all([
    // Only the queens of the runway's season
    supabase
      .from('season_participants')
      .select('participant:participants!inner(id, name, drag_name)')
      .eq('season_id', runway.value.season_id)
      .eq('participants.role', 'concursante'),
    supabase
      .from('looks')
      .select('id, category_id, participant_id, image_url, image2_url, image3_url, image4_url, intro')
      .in('category_id', categoryIds),
    supabase.from('participants').select('id, name, drag_name').eq('role', 'jurado').order('name', { ascending: true }),
    supabase
      .from('runway_guests')
      .select('guest:participants!runway_guests_participant_id_fkey(id, name, drag_name)')
      .eq('runway_id', runway.value.id),
    supabase
      .from('jury_looks')
      .select('id, category_id, participant_id, image_url, image2_url, image3_url, image4_url, intro')
      .in('category_id', categoryIds),
    supabase.from('category_groups').select('id, category_id, position, name').in('category_id', categoryIds).order('position'),
    supabase.from('category_group_photos').select('group_id, category_id, image_url, image2_url, image3_url, image4_url').in('category_id', categoryIds),
    supabase.from('runway_finalists').select('participant_id').eq('runway_id', runway.value.id),
  ])
  if (contestants.error) throw contestants.error
  if (looks.error) throw looks.error
  if (judges.error) throw judges.error
  if (invitations.error) throw invitations.error
  if (juryLooks.error) throw juryLooks.error
  if (groups.error) throw groups.error
  if (groupPhotos.error) throw groupPhotos.error
  if (finalists.error) throw finalists.error

  return {
    contestants: (contestants.data as unknown as { participant: Person }[])
      .map(member => member.participant)
      .sort((a, b) => a.name.localeCompare(b.name)),
    looks: looks.data as QueenLook[],
    // The jury tab lists the jury and the special guests invited to this week
    judges: [
      ...(judges.data as Person[]),
      ...(invitations.data as unknown as { guest: Person }[]).map(invitation => invitation.guest),
    ],
    juryLooks: juryLooks.data as JuryLookSummary[],
    groups: groups.data as GroupSummary[],
    groupPhotos: groupPhotos.data as GroupPhotos[],
    finalistIds: finalists.data.map(row => row.participant_id),
  }
})

const editable = computed(() => canEditLooks(runway.value.status))

// Queens' looks and groups' photos: in the Werk Room they stay hidden (an icon card per uploaded photo) until the admin
// views or edits them; from the runway on they are shown read-only, and `Editar` opens edition while they can still change.
type LooksMode = 'hidden' | 'view' | 'edit'
const initialMode = (): LooksMode => {
  if (runway.value.status === 'draft') return 'edit'
  return runway.value.status === 'werk_room' ? 'hidden' : 'view'
}
const queensMode = ref<LooksMode>(initialMode())
const groupsMode = ref<LooksMode>(initialMode())
watch(() => runway.value.status, () => {
  queensMode.value = initialMode()
  groupsMode.value = initialMode()
})
const queensEditable = computed(() => editable.value && queensMode.value === 'edit')
const groupsEditable = computed(() => editable.value && groupsMode.value === 'edit')
const personName = (person: Person): string => person.drag_name ?? person.name

const lookKey = (categoryId: string, participantId: string): string => `${categoryId}:${participantId}`
const looksByKey = computed(() => new Map(data.value?.looks.map(look => [lookKey(look.category_id, look.participant_id), look])))
const juryLooksByKey = computed(() => new Map(data.value?.juryLooks.map(look => [lookKey(look.category_id, look.participant_id), look])))

// --- Tabs (queens are voted, groups show their photos together, the jury is shown on the homepage) and category ----
type LooksTab = 'queens' | 'groups' | 'jury'
const looksTab = ref<LooksTab>('queens')
const groupsWithPhotos = computed(() => data.value?.groupPhotos.filter(photos => groupPhotoUrls(photos).length > 0).length ?? 0)
const looksTabs = computed<{ id: LooksTab, label: string, done: number, total: number }[]>(() => [
  { id: 'queens', label: 'Reinas', done: data.value?.looks.length ?? 0, total: (data.value?.contestants.length ?? 0) * categories.value.length },
  { id: 'groups', label: 'Grupos', done: groupsWithPhotos.value, total: data.value?.groups.length ?? 0 },
  { id: 'jury', label: 'Jurados', done: data.value?.juryLooks.length ?? 0, total: (data.value?.judges.length ?? 0) * categories.value.length },
])

// In a final: finalists walk the "finalists" categories, the other queens and the jury the "non finalists" ones (DRG-33)
const finalistIds = computed(() => data.value?.finalistIds ?? [])
/** Categories the jury can walk: every one but those reserved for the finalists */
const juryCategories = computed(() => categories.value.filter(item => item.audience !== 'finalists'))
/** Categories offered in the dropdown of the current tab */
const categoryOptions = computed(() => (looksTab.value === 'jury' ? juryCategories.value : categories.value))

const categoryId = ref(categories.value[0]?.id ?? '')
const category = computed(() => categoryOptions.value.find(item => item.id === categoryId.value) ?? null)
// Switching tab can leave the selected category out of the dropdown: fall back to the first one
watch(categoryOptions, (options) => {
  if (!options.some(item => item.id === categoryId.value)) categoryId.value = options[0]?.id ?? ''
})

/** Queens that walk a category: all of them, the finalists, or the rest */
const queensOf = (target: { audience: CategoryAudience } | null) => (data.value?.contestants ?? []).filter(queen =>
  !target || isCategoryOpenTo(target.audience, { isFinalist: finalistIds.value.includes(queen.id), hasFinalists: finalistIds.value.length > 0 }))
const categoryQueens = computed(() => queensOf(category.value))

const categoryGroups = computed(() => data.value?.groups.filter(group => group.category_id === categoryId.value) ?? [])
const groupPhotosById = computed(() => new Map(data.value?.groupPhotos.map(photos => [photos.group_id, photos])))

async function refreshAll(): Promise<void> {
  await Promise.all([refresh(), refreshRunway()])
}

// --- Paste an image from the clipboard to assign it to a queen / judge ----
const pastedFile = ref<File | null>(null)
const pastedPreview = ref<string | null>(null)
const pasteCategoryId = ref('')
const pasteTargetId = ref('')
const pasteSlot = ref<LookSlot>('image_url')
const pasteSaving = ref(false)
const snackbar = useSnackbar()

// Composables need the Nuxt context, so it is created here rather than on paste
const { saveLook, saveJuryLook } = useLookUpload()

const pasteIsJury = computed(() => looksTab.value === 'jury')
const pasteCategory = computed(() => categoryOptions.value.find(item => item.id === pasteCategoryId.value) ?? null)
const pasteCandidates = computed(() => (pasteIsJury.value ? data.value?.judges : queensOf(pasteCategory.value)) ?? [])
const pasteExisting = (personId: string) =>
  (pasteIsJury.value ? juryLooksByKey.value : looksByKey.value).get(lookKey(pasteCategoryId.value, personId))
const pasteTargetLook = computed(() => pasteExisting(pasteTargetId.value))
// Jury looks need an intro and queens need a front photo, so a new look must be filled in by hand / at the front
const pasteTargetBlocked = computed(() => pasteIsJury.value && !!pasteTargetId.value && !pasteTargetLook.value)
const pasteSlotLocked = computed(() => !pasteTargetLook.value)

function optionLabel(person: Person): string {
  return pasteExisting(person.id) ? `${personName(person)} (ya tiene look)` : personName(person)
}

function closePaste(): void {
  if (pasteSaving.value) return
  pastedFile.value = null
}

watch(pastedFile, (next) => {
  if (pastedPreview.value) URL.revokeObjectURL(pastedPreview.value)
  pastedPreview.value = next ? URL.createObjectURL(next) : null
  pasteCategoryId.value = categoryId.value
  pasteTargetId.value = ''
  pasteSlot.value = 'image_url'
})

// Picking a queen / judge preselects the first empty slot of the look (a new look starts at the front)
watch(pasteTargetId, () => {
  const look = pasteTargetLook.value as LookImages | undefined
  pasteSlot.value = look ? LOOK_SLOTS.find(slot => !look[slot.key])?.key ?? 'image_url' : 'image_url'
})

function onPaste(event: ClipboardEvent): void {
  const tabEditable = looksTab.value === 'queens' ? queensEditable.value : editable.value
  if (looksTab.value === 'groups' || !tabEditable || !categories.value.length || pastedFile.value) return
  const image = Array.from(event.clipboardData?.files ?? []).find(file => file.type.startsWith('image/'))
  if (!image) return
  event.preventDefault()
  pastedFile.value = image
}

onMounted(() => document.addEventListener('paste', onPaste))
onBeforeUnmount(() => {
  document.removeEventListener('paste', onPaste)
  if (pastedPreview.value) URL.revokeObjectURL(pastedPreview.value)
})

async function savePasted(): Promise<void> {
  const file = pastedFile.value
  const target = pasteCandidates.value.find(person => person.id === pasteTargetId.value)
  if (!file || !target || !pasteCategoryId.value || pasteTargetBlocked.value || pasteSaving.value) return

  pasteSaving.value = true
  try {
    if (pasteIsJury.value) {
      // Never null: a new jury look is blocked (it needs an intro), so only existing ones get here
      const existing = pasteTargetLook.value as JuryLookSummary
      await saveJuryLook({
        look: existing,
        categoryId: pasteCategoryId.value,
        participantId: target.id,
        files: { [pasteSlot.value]: file },
        removed: [],
        intro: existing.intro,
      })
    }
    else {
      const existing = pasteTargetLook.value as QueenLook | undefined
      await saveLook({
        look: existing ?? null,
        categoryId: pasteCategoryId.value,
        participantId: target.id,
        files: { [pasteSlot.value]: file },
        removed: [],
        intro: existing?.intro ?? null,
      })
    }
    pastedFile.value = null
    await refreshAll()
    snackbar.success('Foto guardada.')
  }
  catch (error) {
    snackbar.error(toErrorMessage(error))
  }
  finally {
    pasteSaving.value = false
  }
}
</script>

<template>
  <section v-if="!categories.length" class="section">
    <p class="empty">
      Antes de subir looks, añade una categoría en <NuxtLink :to="`/admin/runways/${runway.id}/categories`" class="link">Categorías</NuxtLink>.
    </p>
  </section>

  <section v-else class="section" aria-labelledby="looks-title">
    <h2 id="looks-title" class="sr-only">
      Looks
    </h2>

    <div class="tabs" role="tablist" aria-labelledby="looks-title">
      <button
        v-for="tab in looksTabs"
        :id="`looks-tab-${tab.id}`"
        :key="tab.id"
        type="button"
        role="tab"
        class="tabs__tab"
        :class="{ 'tabs__tab--active': looksTab === tab.id }"
        :aria-selected="looksTab === tab.id"
        :aria-controls="`looks-panel-${tab.id}`"
        :tabindex="looksTab === tab.id ? 0 : -1"
        @click="looksTab = tab.id"
      >
        {{ tab.label }} ({{ tab.done }} / {{ tab.total }})
      </button>
    </div>

    <div v-if="categoryOptions.length > 1" class="field">
      <label for="looks-category" class="field__label">Categoría</label>
      <select id="looks-category" v-model="categoryId" class="field__input">
        <option v-for="item in categoryOptions" :key="item.id" :value="item.id">
          {{ item.title }}
        </option>
      </select>
    </div>

    <p v-if="loadError" class="form-error" role="alert">
      {{ toErrorMessage(loadError) }}
    </p>
    <p v-else-if="!editable" class="hint">
      La votación ya abrió: los looks no se pueden modificar.
    </p>

    <div
      v-show="looksTab === 'queens'"
      id="looks-panel-queens"
      role="tabpanel"
      aria-labelledby="looks-tab-queens"
    >
      <p v-if="queensEditable" class="hint">
        Cada reina tiene un look por categoría, con hasta 4 fotos. Haz clic en una foto para elegirla, o pega una imagen del portapapeles (Ctrl+V) para asignarla.
      </p>
      <p v-else-if="queensMode === 'hidden'" class="hint">
        Los looks de las reinas están ocultos mientras la semana está en Werk Room.
      </p>
      <div v-if="data?.contestants.length && category && editable && !queensEditable" class="form-actions looks-actions">
        <button v-if="queensMode === 'hidden'" type="button" class="btn btn--ghost" @click="queensMode = 'view'">
          Ver los looks
        </button>
        <button type="button" class="btn btn--primary" @click="queensMode = 'edit'">
          Editar
        </button>
      </div>
      <div v-else-if="queensMode === 'edit' && runway.status !== 'draft'" class="form-actions looks-actions">
        <button type="button" class="btn btn--ghost" @click="queensMode = initialMode()">
          Terminar de editar
        </button>
      </div>
      <p v-if="category && category.audience !== 'everyone'" class="hint">
        {{ category.audience === 'finalists' ? 'Solo las finalistas desfilan en esta categoría.' : 'Esta categoría es para el resto de reinas: las finalistas no desfilan aquí. Hay que confirmar las finalistas antes de subir looks.' }}
      </p>
      <ul v-if="categoryQueens.length && category" class="row-list">
        <LookEditRow
          v-for="contestant in categoryQueens"
          :key="`${category.id}:${contestant.id}`"
          :category-id="category.id"
          :contestant="contestant"
          :look="looksByKey.get(lookKey(category.id, contestant.id)) ?? null"
          :editable="queensEditable"
          :concealed="queensMode === 'hidden'"
          @changed="refreshAll()"
        />
      </ul>
      <p v-else-if="data?.contestants.length" class="empty">
        Aún no hay reinas para esta categoría: confirma las finalistas en la página de la semana.
      </p>
      <p v-else class="empty">
        Aún no hay concursantes en la temporada. Añádelas en <NuxtLink to="/admin/seasons" class="link">Temporadas</NuxtLink>.
      </p>
    </div>

    <div
      v-show="looksTab === 'groups'"
      id="looks-panel-groups"
      role="tabpanel"
      aria-labelledby="looks-tab-groups"
    >
      <p v-if="category?.kind !== 'group'" class="empty">
        Esta categoría es individual: solo las categorías grupales tienen fotos de grupo.
      </p>
      <p v-else-if="categoryGroups.length < 2" class="empty">
        Crea los grupos de esta categoría en
        <NuxtLink :to="`/admin/runways/${runway.id}/categories`" class="link">Categorías</NuxtLink>
        para subir sus fotos.
      </p>
      <template v-else>
        <p v-if="groupsEditable" class="hint">
          Cada grupo tiene hasta 4 fotos apaisadas (16:9 o 5:3) que se muestran juntas. Las integrantes también pueden subirlas desde la Werk Room.
        </p>
        <p v-else-if="groupsMode === 'hidden'" class="hint">
          Las fotos de los grupos están ocultas mientras la semana está en Werk Room.
        </p>
        <div v-if="editable && !groupsEditable" class="form-actions looks-actions">
          <button v-if="groupsMode === 'hidden'" type="button" class="btn btn--ghost" @click="groupsMode = 'view'">
            Ver las fotos
          </button>
          <button type="button" class="btn btn--primary" @click="groupsMode = 'edit'">
            Editar
          </button>
        </div>
        <div v-else-if="groupsMode === 'edit' && runway.status !== 'draft'" class="form-actions looks-actions">
          <button type="button" class="btn btn--ghost" @click="groupsMode = initialMode()">
            Terminar de editar
          </button>
        </div>
        <ul class="row-list">
          <li v-for="group in categoryGroups" :key="group.id" class="card group-block">
            <h3>{{ group.name }}</h3>
            <GroupPhotosEditor
              :category-id="group.category_id"
              :group-id="group.id"
              :group-name="group.name"
              :photos="groupPhotosById.get(group.id) ?? null"
              :editable="groupsEditable"
              :concealed="groupsMode === 'hidden'"
              display="grid"
              @changed="refreshAll()"
            />
          </li>
        </ul>
      </template>
    </div>

    <div
      v-show="looksTab === 'jury'"
      id="looks-panel-jury"
      role="tabpanel"
      aria-labelledby="looks-tab-jury"
    >
      <p class="hint looks-actions">
        Aquí están los looks del jurado y de los invitados especiales de la semana. Cada uno tiene un look por categoría, con hasta 4 fotos y una presentación obligatoria: se muestran en la portada mientras la semana está en Pasarela. Haz clic en una foto para elegirla, o pega una imagen del portapapeles (Ctrl+V) para asignarla.
      </p>
      <ul v-if="data?.judges.length && category" class="row-list">
        <AdminJuryLookRow
          v-for="judge in data.judges"
          :key="`${category.id}:${judge.id}`"
          :category-id="category.id"
          :judge="judge"
          :look="juryLooksByKey.get(lookKey(category.id, judge.id)) ?? null"
          :editable="editable"
          @changed="refreshAll()"
        />
      </ul>
      <p v-else class="empty">
        Aún no hay jurados ni invitados especiales. Asigna el rol en <NuxtLink to="/admin/participants" class="link">Participantes</NuxtLink> o invita a alguien en <NuxtLink :to="`/admin/runways/${runway.id}/guests`" class="link">Invitados</NuxtLink>.
      </p>
    </div>
  </section>

  <AppModal
    :open="pastedFile !== null"
    :title="pasteIsJury ? 'Asignar imagen a un jurado' : 'Asignar imagen a una reina'"
    @close="closePaste"
  >
    <form class="form" @submit.prevent="savePasted">
      <img v-if="pastedPreview" class="paste-preview" :src="pastedPreview" alt="Imagen pegada">
      <div v-if="categoryOptions.length > 1" class="field">
        <label for="paste-category" class="field__label">Categoría</label>
        <select id="paste-category" v-model="pasteCategoryId" class="field__input" required @change="pasteTargetId = ''">
          <option v-for="item in categoryOptions" :key="item.id" :value="item.id">
            {{ item.title }}
          </option>
        </select>
      </div>
      <div class="field">
        <label for="paste-target" class="field__label">{{ pasteIsJury ? 'Jurado' : 'Reina' }}</label>
        <select id="paste-target" v-model="pasteTargetId" class="field__input" required>
          <option value="" disabled>
            Selecciona…
          </option>
          <option v-for="person in pasteCandidates" :key="person.id" :value="person.id">
            {{ optionLabel(person) }}
          </option>
        </select>
      </div>
      <div class="field">
        <label for="paste-slot" class="field__label">Foto</label>
        <select id="paste-slot" v-model="pasteSlot" class="field__input" :disabled="pasteSlotLocked">
          <option v-for="slot in LOOK_SLOTS" :key="slot.key" :value="slot.key">
            {{ slot.label }}
          </option>
        </select>
      </div>
      <p v-if="pasteTargetBlocked" class="hint">
        Los jurados necesitan una presentación: sube su primera foto desde su fila.
      </p>
      <p v-else-if="pasteSlotLocked && pasteTargetId" class="hint">
        Un look nuevo empieza con la Foto 1.
      </p>
      <div>
        <button type="submit" class="btn btn--primary" :disabled="!pasteTargetId || pasteTargetBlocked || pasteSaving">
          {{ pasteSaving ? 'Guardando…' : 'Asignar' }}
        </button>
      </div>
    </form>
  </AppModal>
</template>

<style scoped lang="scss">
.looks-actions {
  margin-bottom: var(--space-4);
}

.group-block {
  display: grid;
  gap: var(--space-3);
}
</style>
