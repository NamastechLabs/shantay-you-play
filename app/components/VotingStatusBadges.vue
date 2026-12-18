<script setup lang="ts">
export interface VotingPerson {
  id: string
  name: string
  avatar: string | null
  hasVoted: boolean
}

const props = defineProps<{ people: VotingPerson[] }>()

const votedCount = computed(() => props.people.filter(person => person.hasVoted).length)
const headline = computed(() => {
  const total = props.people.length
  if (votedCount.value === total) return '¡Todas soltaron su Top 3! Qué puntualidad, reinas.'
  if (votedCount.value === 0) return 'Las urnas aún están vírgenes. ¡A votar, reinas!'
  return `${votedCount.value} de ${total} ya soltaron su Top 3`
})
</script>

<template>
  <section v-if="people.length" class="voting-status" aria-labelledby="voting-status-title">
    <h2 id="voting-status-title" class="voting-status__title">
      ¿Quién ya votó?
    </h2>
    <p class="voting-status__headline" role="status">
      {{ headline }}
    </p>
    <ul class="voting-status__list">
      <li
        v-for="person in people"
        :key="person.id"
        class="vote-pill"
        :class="person.hasVoted ? 'vote-pill--voted' : 'vote-pill--pending'"
      >
        <span class="avatar vote-pill__avatar">
          <img v-if="person.avatar" :src="person.avatar" alt="" class="avatar__img">
          <span v-else class="avatar__initial vote-pill__initial" aria-hidden="true">{{ person.name.charAt(0).toUpperCase() }}</span>
        </span>
        <span class="vote-pill__name">{{ person.name }}</span>
        <span class="vote-pill__state" aria-hidden="true">{{ person.hasVoted ? '✓' : '○' }}</span>
        <span class="sr-only">{{ person.hasVoted ? ': ya votó' : ': todavía no ha votado' }}</span>
      </li>
    </ul>
  </section>
</template>

<style scoped lang="scss">
.voting-status {
  display: grid;
  gap: var(--space-2);
  justify-self: stretch;
  padding: var(--space-3) var(--space-4);
  background-color: color-mix(in srgb, var(--color-surface) 70%, transparent);
  border: 1px solid var(--color-border);
  border-radius: var(--radius-md);
}

.voting-status__title {
  font-size: 1.125rem;
}

.voting-status__headline {
  font-size: 0.875rem;
  color: var(--color-text-muted);
}

.voting-status__list {
  display: flex;
  flex-wrap: wrap;
  gap: var(--space-2);
  padding: 0;
  margin: 0;
  list-style: none;
}

.vote-pill {
  display: inline-flex;
  align-items: center;
  gap: var(--space-2);
  max-width: 100%;
  padding: var(--space-1) var(--space-3) var(--space-1) var(--space-1);
  font-size: 0.875rem;
  font-weight: 600;
  border: 1px solid transparent;
  border-radius: var(--radius-pill);

  &--voted {
    color: var(--color-on-accent);
    background-color: var(--color-success);
  }

  // Grey and a bit faded: still waiting for her ballot
  &--pending {
    color: var(--color-text-muted);
    background-color: var(--color-surface-raised);
    border-color: var(--color-border);
  }
}

.vote-pill__avatar {
  width: 1.75rem;
  height: 1.75rem;
  border-width: 1px;
}

.vote-pill--pending .vote-pill__avatar {
  filter: grayscale(1);
  opacity: 0.8;
}

.vote-pill__initial {
  font-size: 0.875rem;
}

.vote-pill__name {
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.vote-pill__state {
  font-weight: 700;
}
</style>
