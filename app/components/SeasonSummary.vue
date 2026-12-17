<script setup lang="ts">
import type { SeasonReviewQueen } from '~/composables/useRunwayResults'

/**
 * Full-screen, video-style review of the whole season, played when the grand final opens its runway (DRG-36):
 * a title card, then every queen's best and worst moment (her most and least voted look of the season) and a
 * closing card. Same format as the voting summary (RunwayVotingSummary), built from live data, but each scene is a
 * film frame: it bursts up and decelerates over the previous one, which shrinks, dims and moves up.
 * Emits `close` when the viewer leaves it.
 */
type Scene
  = | { key: string, kind: 'title', ms: number }
    | { key: string, kind: 'look', ms: number, queen: SeasonReviewQueen, moment: 'best' | 'worst' }
    | { key: string, kind: 'outro', ms: number }

const props = defineProps<{
  queens: SeasonReviewQueen[]
}>()
const emit = defineEmits<{ close: [] }>()

const TITLE_MS = 3600
const LOOK_SCENE_MS = 3500
/** The backdrop comes in first, then the first scene */
const BACKDROP_MS = 500
const SPARKLES = 7

const reduced = import.meta.client && window.matchMedia('(prefers-reduced-motion: reduce)').matches

const scenes = computed<Scene[]>(() => [
  { key: 'title', kind: 'title', ms: TITLE_MS },
  ...props.queens.flatMap((queen): Scene[] => [
    { key: `best-${queen.id}`, kind: 'look', ms: LOOK_SCENE_MS, queen, moment: 'best' },
    ...(queen.worst ? [{ key: `worst-${queen.id}`, kind: 'look', ms: LOOK_SCENE_MS, queen, moment: 'worst' } as Scene] : []),
  ]),
  // The closing card waits for the viewer
  { key: 'outro', kind: 'outro', ms: 0 },
])

const started = ref(false)
const index = ref(0)
/** Changes on replay so every scene animates again */
const run = ref(0)
const current = computed(() => scenes.value[index.value]!)

let backdropTimer: ReturnType<typeof setTimeout> | undefined
let sceneTimer: ReturnType<typeof setTimeout> | undefined

function schedule(): void {
  clearTimeout(sceneTimer)
  if (reduced || !started.value || !current.value.ms) return
  sceneTimer = setTimeout(next, current.value.ms)
}

function next(): void {
  if (index.value < scenes.value.length - 1) index.value += 1
}

function previous(): void {
  if (index.value > 0) index.value -= 1
}

// --- Film-frame transitions (DRG-36): every scene is a full-screen layer. The incoming one bursts up from the
// bottom and decelerates into place (exponential ease-out); the one underneath scales down, dims and shifts up.
// Only the previous and the next layer exist, so photos are downloaded early but few are in the page.
const renderedScenes = computed(() =>
  scenes.value.flatMap((scene, position) => (Math.abs(position - index.value) <= 1 ? [{ scene, position }] : [])),
)

function layerState(position: number): 'past' | 'active' | 'future' {
  return position < index.value ? 'past' : position === index.value ? 'active' : 'future'
}

// Wheel, swipe and arrows move one frame at a time; the lock keeps fast gestures from skipping frames
const LOCK_MS = 700
const SWIPE_PX = 50
let lockedUntil = 0
let touchStartY: number | null = null

function go(direction: 1 | -1): void {
  const now = Date.now()
  if (now < lockedUntil) return
  lockedUntil = now + LOCK_MS
  if (direction === 1) next()
  else previous()
}

function onWheel(event: WheelEvent): void {
  if (Math.abs(event.deltaY) > 20) go(event.deltaY > 0 ? 1 : -1)
}

function onTouchStart(event: TouchEvent): void {
  touchStartY = event.touches[0]?.clientY ?? null
}

function onTouchEnd(event: TouchEvent): void {
  const endY = event.changedTouches[0]?.clientY
  if (touchStartY !== null && endY !== undefined && Math.abs(touchStartY - endY) > SWIPE_PX) go(touchStartY > endY ? 1 : -1)
  touchStartY = null
}

function replay(): void {
  index.value = 0
  run.value += 1
  schedule()
}

function onStageClick(): void {
  if (current.value.kind !== 'outro') go(1)
}

function onKeydown(event: KeyboardEvent): void {
  if (event.key === 'Escape') emit('close')
  else if (event.key === 'ArrowRight' || event.key === 'ArrowDown' || event.key === 'PageDown') go(1)
  else if (event.key === 'ArrowLeft' || event.key === 'ArrowUp' || event.key === 'PageUp') go(-1)
}

/** Download every photo up front so scenes never pop in half loaded */
function preload(): void {
  for (const queen of props.queens) {
    new Image().src = queen.best.url
    if (queen.worst) new Image().src = queen.worst.url
  }
}

const closeButton = ref<HTMLButtonElement | null>(null)

watch(index, schedule)

onMounted(() => {
  document.documentElement.style.overflow = 'hidden'
  window.addEventListener('keydown', onKeydown)
  preload()
  closeButton.value?.focus()
  backdropTimer = setTimeout(() => {
    started.value = true
    schedule()
  }, reduced ? 0 : BACKDROP_MS)
})

onBeforeUnmount(() => {
  clearTimeout(backdropTimer)
  clearTimeout(sceneTimer)
  document.documentElement.style.overflow = ''
  window.removeEventListener('keydown', onKeydown)
})

function momentLabel(moment: 'best' | 'worst'): string {
  return moment === 'best' ? 'Su mejor momento' : 'Su momento más difícil'
}
</script>

<template>
  <div class="summary" :class="{ 'summary--static': reduced }" role="dialog" aria-modal="true" aria-label="Resumen de la temporada">
    <!-- Progress, one segment per scene (not needed when nothing moves by itself) -->
    <ol v-if="!reduced" class="summary__progress" aria-hidden="true">
      <li v-for="(scene, position) in scenes" :key="scene.key" class="summary__segment">
        <span
          :key="`${run}-${position}-${index === position}`"
          class="summary__fill"
          :class="{
            'summary__fill--done': position < index || (position === index && !scene.ms),
            'summary__fill--running': position === index && !!scene.ms,
          }"
          :style="{ '--scene-ms': `${scene.ms}ms` }"
        />
      </li>
    </ol>

    <button ref="closeButton" type="button" class="btn btn--secondary summary__close" @click="emit('close')">
      {{ reduced || current.kind === 'outro' ? 'Cerrar' : 'Saltar' }}
    </button>

    <!-- Sparkles are decoration: the theme colors them (and the glow) through its tokens -->
    <template v-if="!reduced">
      <span v-for="n in SPARKLES" :key="n" class="summary__sparkle" :style="{ '--n': n }" aria-hidden="true">✦</span>
    </template>

    <!-- A click, a wheel turn or a swipe moves on to the next scene -->
    <div
      v-if="started"
      class="summary__stage"
      aria-live="polite"
      @click="onStageClick"
      @wheel.passive="onWheel"
      @touchstart.passive="onTouchStart"
      @touchend.passive="onTouchEnd"
    >
      <section
        v-for="{ scene, position } in (reduced ? scenes.map((scene, position) => ({ scene, position })) : renderedScenes)"
        :key="`${run}-${scene.key}`"
        class="layer"
        :class="[`layer--${reduced ? 'active' : layerState(position)}`, `scene--${scene.kind}`]"
        :inert="!reduced && layerState(position) !== 'active'"
      >
        <!-- The inner box stretches and blurs while the layer is at peak speed -->
        <div class="scene">
          <template v-if="scene.kind === 'title'">
            <p class="kicker scene__in" style="--d: 0.25s">
              Antes de la gran final
            </p>
            <h2 class="display scene__title scene__in" style="--d: 0.4s">
              El repaso de la temporada
            </h2>
            <p class="lead scene__lead scene__in" style="--d: 0.7s">
              Los mejores momentos y los más difíciles de cada reina
            </p>
          </template>

          <template v-else-if="scene.kind === 'look'">
            <p class="kicker scene__in" :class="{ 'scene__moment--worst': scene.moment === 'worst' }" style="--d: 0.25s">
              {{ momentLabel(scene.moment) }} · Semana {{ (scene.moment === 'best' ? scene.queen.best : scene.queen.worst!).weekNumber }}
            </p>
            <div class="scene__frame">
              <img
                class="scene__photo"
                :src="(scene.moment === 'best' ? scene.queen.best : scene.queen.worst!).url"
                :alt="`${momentLabel(scene.moment)} de ${scene.queen.name}`"
                draggable="false"
              >
            </div>
            <h2 class="display scene__name scene__in" style="--d: 0.5s">
              {{ scene.queen.name }}
            </h2>
          </template>

          <template v-else>
            <h2 class="display scene__title scene__in" style="--d: 0.25s">
              ¡Que empiece la gran final!
            </h2>
            <p class="lead scene__lead scene__in" style="--d: 0.45s">
              Ya has repasado toda la temporada. Es hora de desfilar.
            </p>
            <div class="scene__actions scene__in" style="--d: 0.65s">
              <button type="button" class="btn btn--primary" @click.stop="emit('close')">
                A la pasarela
              </button>
              <button type="button" class="btn btn--secondary" @click.stop="replay">
                Repetir el resumen
              </button>
            </div>
          </template>
        </div>
      </section>
    </div>
  </div>
</template>

<style scoped lang="scss">
.summary {
  position: fixed;
  inset: 0;
  z-index: 100;
  display: grid;
  overflow: hidden;
  color: var(--color-text);
  background: var(--page-backdrop), var(--color-page);
  animation: summary-in 0.5s ease both;
}

// Reduced motion: every scene is listed one under the other
.summary--static {
  overflow-y: auto;
}

.summary__progress {
  position: absolute;
  top: var(--space-3);
  right: var(--space-4);
  left: var(--space-4);
  z-index: 2;
  display: flex;
  gap: 4px;
  margin: 0;
  padding: 0;
  list-style: none;
}

.summary__segment {
  flex: 1;
  height: 4px;
  overflow: hidden;
  background: color-mix(in srgb, var(--color-text) 18%, transparent);
  border-radius: var(--radius-pill);
}

.summary__fill {
  display: block;
  width: 100%;
  height: 100%;
  background: var(--color-primary);
  box-shadow: var(--glow-primary);
  transform: scaleX(0);
  transform-origin: left;
}

.summary__fill--done {
  transform: scaleX(1);
}

.summary__fill--running {
  animation: summary-fill var(--scene-ms) linear both;
}

.summary__close {
  position: absolute;
  right: var(--space-4);
  bottom: var(--space-4);
  z-index: 3;
}

.summary__stage {
  position: relative;
  min-height: 0;
  overflow: hidden;
  cursor: pointer;
}

// One full-screen frame per scene. Fast-to-slow: it bursts up and settles with an aggressive ease-out.
$burst-ease: cubic-bezier(0.16, 1, 0.3, 1);
$burst-time: 1.1s;

.layer {
  position: absolute;
  inset: 0;
  display: grid;
  place-items: center;
  padding: var(--space-6) var(--space-4) calc(var(--space-6) + var(--space-5));
  background: var(--page-backdrop), var(--color-page);
  transform: translate3d(0, 100%, 0);
  transition: transform $burst-time $burst-ease, filter $burst-time $burst-ease;
  will-change: transform, filter;
}

.layer--active {
  transform: none;
}

// The frame underneath: smaller, dimmer and a little higher, for depth
.layer--past {
  transform: translate3d(0, -6%, 0) scale(0.92);
  filter: brightness(0.5);
  pointer-events: none;
}

.layer--future {
  pointer-events: none;
}

.scene {
  display: grid;
  gap: var(--space-3);
  justify-items: center;
  width: 100%;
  max-width: 34rem;
  text-align: center;
}

// Motion blur and vertical stretch only at the peak of the burst; sharp again as it slows down
.layer--active .scene {
  animation: scene-burst $burst-time $burst-ease both;
  transform-origin: 50% 100%;
}

.scene__in {
  animation: scene-rise 0.7s $burst-ease both;
  animation-delay: var(--d, 0s);
}

.scene--look .scene {
  max-width: min(92vw, 44rem);
}

// Reduced motion: every scene is listed one under the other, no movement at all
.summary--static .summary__stage {
  display: block;
  overflow-y: auto;
  cursor: default;
}

.summary--static .layer {
  position: relative;
  min-height: 70dvh;
  transform: none;
  transition: none;
}

.summary--static .scene,
.summary--static .scene__in {
  animation: none;
}

.scene__title {
  margin: 0;
  font-size: clamp(2.2rem, 10vw, 3.6rem);
  color: var(--color-title);
  text-shadow: var(--glow-primary);
}

.scene__name {
  margin: 0;
  font-size: clamp(1.8rem, 8vw, 2.8rem);
  color: var(--color-title);
}

.scene__lead {
  margin: 0;
}

// The worst moment is told with the muted tone, never with an alarming color
.scene__moment--worst {
  color: var(--color-text-muted);
}

.scene__actions {
  display: flex;
  flex-wrap: wrap;
  gap: var(--space-3);
  justify-content: center;
}

// The photo box has a fixed size, so the name never moves. The photo keeps its own proportions (never cropped)
.scene__frame {
  --photo-max-height: min(54dvh, 32rem);

  display: grid;
  place-items: center;
  width: 100%;
  height: var(--photo-max-height);
}

.scene__photo {
  display: block;
  width: auto;
  height: auto;
  max-width: min(92vw, 44rem);
  max-height: var(--photo-max-height);
  border: 3px solid var(--color-surface);
  border-radius: var(--radius-lg);
  box-shadow: var(--shadow-raised), var(--glow-primary);
  user-select: none;
}

// Fixed spots (top, left) so the sparkles are spread over the screen but never move around
$sparkle-spots: (8%, 12%), (18%, 82%), (34%, 6%), (46%, 90%), (62%, 14%), (74%, 78%), (86%, 40%);

@for $spot from 1 through length($sparkle-spots) {
  .summary__sparkle:nth-of-type(#{$spot}) {
    top: nth(nth($sparkle-spots, $spot), 1);
    left: nth(nth($sparkle-spots, $spot), 2);
  }
}

.summary__sparkle {
  position: absolute;
  font-size: calc(0.9rem + var(--n) * 0.18rem);
  color: var(--color-highlight);
  text-shadow: var(--glow-accent);
  opacity: 0;
  pointer-events: none;
  animation: summary-twinkle 2.6s ease-in-out infinite;
  animation-delay: calc(var(--n) * 0.37s);
}

@keyframes summary-in {
  from { opacity: 0; }
  to { opacity: 1; }
}

@keyframes summary-fill {
  from { transform: scaleX(0); }
  to { transform: scaleX(1); }
}

@keyframes scene-burst {
  0% { transform: scaleY(1.1); filter: blur(7px); }
  45% { transform: scaleY(1.03); filter: blur(2px); }
  100% { transform: scaleY(1); filter: blur(0); }
}

@keyframes scene-rise {
  from { opacity: 0; transform: translate3d(0, 24px, 0); }
  to { opacity: 1; transform: none; }
}

@keyframes summary-twinkle {
  0%, 100% { opacity: 0; transform: scale(0.4) rotate(0deg); }
  50% { opacity: 0.9; transform: scale(1.2) rotate(45deg); }
}

@media (prefers-reduced-motion: reduce) {
  .layer,
  .scene,
  .scene__in {
    animation: none;
    transition: none;
  }

  .summary {
    animation-duration: 0.01s;
  }
}
</style>
