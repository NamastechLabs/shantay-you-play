<script setup lang="ts">
definePageMeta({ middleware: 'jurado' })

const route = useRoute()
const supabase = useSupabaseClient()
const seasonId = String(route.params.id)

const { data, error: loadError, refresh } = await useAsyncData(`admin-season-${seasonId}`, async () => {
  const season = await supabase
    .from('seasons')
    .select('id, name, total_runways, status, runways(count)')
    .eq('id', seasonId)
    .maybeSingle()
  if (season.error) throw season.error
  if (!season.data) return null

  const { runways, ...fields } = season.data
  return { season: fields, runwayCount: runways[0]?.count ?? 0 }
})

if (!loadError.value && !data.value) {
  throw createError({ statusCode: 404, statusMessage: 'Temporada no encontrada', fatal: true })
}

const season = computed(() => data.value?.season ?? null)

// The section pages only render when the season loaded, so the non-null assertion is safe
provideAdminSeason({
  season: computed(() => data.value!.season),
  runwayCount: computed(() => data.value?.runwayCount ?? 0),
  refresh: async () => {
    await refresh()
  },
})

const sections = computed(() => [
  { to: `/admin/seasons/${seasonId}`, label: 'General', exact: true },
  { to: `/admin/seasons/${seasonId}/participants`, label: 'Participantes', exact: false },
  { to: `/admin/seasons/${seasonId}/rules`, label: 'Reglas', exact: false },
])
const isActive = (section: { to: string, exact: boolean }): boolean =>
  section.exact ? route.path === section.to : route.path.startsWith(section.to)
</script>

<template>
  <main v-if="season" class="page page--admin">
    <AppNav />
    <AppBreadcrumb
      :items="[
        { label: 'Inicio', to: '/' },
        { label: 'Temporadas', to: '/admin/seasons' },
        { label: season.name },
      ]"
    />

    <header class="page-header">
      <h1>{{ season.name }}</h1>
      <span class="badge" :class="SEASON_STATUS_BADGES[season.status]">{{ SEASON_STATUS_LABELS[season.status] }}</span>
    </header>

    <nav class="tabs" aria-label="Secciones de la temporada">
      <NuxtLink
        v-for="section in sections"
        :key="section.to"
        :to="section.to"
        class="tabs__tab"
        :class="{ 'tabs__tab--active': isActive(section) }"
        :aria-current="isActive(section) ? 'page' : undefined"
      >
        {{ section.label }}
      </NuxtLink>
    </nav>

    <NuxtPage />
  </main>

  <main v-else class="page page--admin">
    <AppNav />
    <AppBreadcrumb :items="[{ label: 'Inicio', to: '/' }, { label: 'Temporadas', to: '/admin/seasons' }]" />
    <p class="form-error" role="alert">
      {{ toErrorMessage(loadError) }}
    </p>
  </main>
</template>
