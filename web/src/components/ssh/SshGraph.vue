<script setup lang="ts">
// The drawing of the map: drag a dot to move it, drag the background to look around, and zoom with the
// wheel, two fingers or the buttons. It knows nothing about SSH beyond the dots and lines it is given.
import {
  CircleHelp,
  Database,
  Globe,
  KeyRound,
  Laptop,
  Maximize,
  Monitor,
  Router,
  Server,
  Smartphone,
  Wand2,
  ZoomIn,
  ZoomOut,
} from '@lucide/vue'
import type { Simulation } from 'd3-force'
import { computed, onMounted, onUnmounted, ref, shallowRef, triggerRef, watch } from 'vue'
import { Button } from '@/components/ui/button'
import { keep, kept } from '@/lib/keep'
import type { Dot, Line } from '@/lib/sshmap'
import type { Spot, Spots } from '@/lib/untangle'
import { startUntangling } from '@/lib/untangle'

/** `name` is under which the places of moved dots are kept on this device. */
const props = defineProps<{ dots: Dot[]; lines: Line[]; name: string; label: string }>()
const chosen = defineModel<string>({ default: '' })

const ICONS: Record<string, any> = {
  laptop: Laptop,
  desktop: Monitor,
  server: Server,
  storage: Database,
  network: Router,
  phone: Smartphone,
  domain: Globe,
  key: KeyRound,
  hidden: CircleHelp,
}
const iconOf = (d: Dot) => (d.type === 'server' && d.kind === 'server' && d.away ? Globe : ICONS[d.kind] || Server)
const R = 24
const short = (s: string) => (s.length > 26 ? s.slice(0, 25) + '…' : s)

/* places */
const spots = shallowRef<Spots>(new Map())
let sim: Simulation<Spot, undefined> | undefined
const readKept = (): Record<string, [number, number]> => {
  try {
    const v = JSON.parse(kept(props.name) || '{}')
    return Object.fromEntries(
      Object.entries(v).filter(([, p]) => Array.isArray(p) && p.length === 2 && p.every(Number.isFinite)),
    ) as any
  } catch {
    return {}
  }
}
const calm = () => matchMedia('(prefers-reduced-motion: reduce)').matches
const layOut = () => {
  sim?.stop()
  const s = startUntangling(props.dots, props.lines, readKept(), size.value.w / size.value.h, () => triggerRef(spots))
  sim = s.sim
  spots.value = s.spots
}
/** Moves the others out of the way, in view or at once. */
const settle = () => {
  if (calm()) {
    sim?.alpha(0.5).tick(200)
    triggerRef(spots)
  } else sim?.alpha(0.5).restart()
}
const put = (id: string, x: number, y: number) => {
  const s = spots.value.get(id)
  if (!s) return
  s.fx = s.x = x
  s.fy = s.y = y
  triggerRef(spots)
}
const remember = (id: string) => {
  const s = spots.value.get(id)
  if (s) keep(props.name, JSON.stringify({ ...readKept(), [id]: [Math.round(s.x), Math.round(s.y)] }))
}
const untangle = () => {
  keep(props.name, '{}')
  layOut()
  fit()
}

/* what part you look at: how far it is moved, and how large it is */
const box = ref<SVGSVGElement>()
const size = ref({ w: 800, h: 400 })
const view = ref({ x: 400, y: 200, k: 1 })
const fit = () => {
  const all = [...spots.value.values()]
  if (!all.length) return
  const xs = all.map(s => s.x)
  const ys = all.map(s => s.y)
  const [left, right, top, bottom] = [
    Math.min(...xs) - 75,
    Math.max(...xs) + 75,
    Math.min(...ys) - 40,
    Math.max(...ys) + 60,
  ]
  const room = size.value.h - 56 // the buttons are in the top
  const k = Math.min(1.25, size.value.w / (right - left), room / (bottom - top))
  view.value = { k, x: size.value.w / 2 - (k * (left + right)) / 2, y: 56 + room / 2 - (k * (top + bottom)) / 2 }
}
const zoom = (by: number, x = size.value.w / 2, y = size.value.h / 2) => {
  const v = view.value
  const k = Math.max(0.2, Math.min(4, v.k * by))
  view.value = { k, x: x - ((x - v.x) * k) / v.k, y: y - ((y - v.y) * k) / v.k }
}
const at = (e: { clientX: number; clientY: number }) => {
  const r = box.value!.getBoundingClientRect()
  return { x: e.clientX - r.left, y: e.clientY - r.top }
}
const inside = (p: { x: number; y: number }) => ({
  x: (p.x - view.value.x) / view.value.k,
  y: (p.y - view.value.y) / view.value.k,
})

/* fingers and mouse */
const fingers = new Map<number, { x: number; y: number }>()
let held: { id: string; dx: number; dy: number } | null = null
let start = { x: 0, y: 0 }
let dragged = false
/** The wheel scrolls the page, until you pressed the map. */
const awake = ref(false)
const down = (e: PointerEvent, id = '') => {
  if (e.button) return
  const p = at(e)
  box.value!.setPointerCapture(e.pointerId)
  fingers.set(e.pointerId, p)
  awake.value = true
  if (fingers.size > 1) {
    drop()
    return
  }
  start = p
  dragged = false
  const s = spots.value.get(id)
  const q = inside(p)
  held = s ? { id, dx: s.x - q.x, dy: s.y - q.y } : null
}
const move = (e: PointerEvent) => {
  const before = fingers.get(e.pointerId)
  if (!before) return
  const p = at(e)
  if (fingers.size === 2) {
    const other = [...fingers].find(([i]) => i !== e.pointerId)![1]
    const far = (q: typeof p) => Math.hypot(q.x - other.x, q.y - other.y) || 1
    dragged = true
    view.value.x += (p.x - before.x) / 2
    view.value.y += (p.y - before.y) / 2
    zoom(far(p) / far(before), (p.x + other.x) / 2, (p.y + other.y) / 2)
  } else if (dragged || Math.hypot(p.x - start.x, p.y - start.y) > 5) {
    if (held) {
      if (!dragged && !calm()) sim?.alphaTarget(0.25).restart()
      const q = inside(p)
      put(held.id, q.x + held.dx, q.y + held.dy)
    } else view.value = { ...view.value, x: view.value.x + p.x - before.x, y: view.value.y + p.y - before.y }
    dragged = true
  }
  fingers.set(e.pointerId, p)
}
/** Lets go of the dot that is held. It stays there. */
const drop = () => {
  if (held && dragged) {
    remember(held.id)
    sim?.alphaTarget(0)
    if (calm()) settle()
  }
  held = null
}
const up = (e: PointerEvent) => {
  if (!fingers.delete(e.pointerId)) return
  if (!dragged && e.type === 'pointerup') chosen.value = held && held.id !== chosen.value ? held.id : ''
  drop()
}
const wheel = (e: WheelEvent) => {
  if (!awake.value && !e.ctrlKey) return
  e.preventDefault()
  const p = at(e)
  zoom(Math.exp(-e.deltaY * (e.deltaMode ? 0.05 : 0.002)), p.x, p.y)
}
const ARROWS: Record<string, [number, number]> = {
  ArrowLeft: [-20, 0],
  ArrowRight: [20, 0],
  ArrowUp: [0, -20],
  ArrowDown: [0, 20],
}
const press = (e: KeyboardEvent, id: string) => {
  const s = spots.value.get(id)
  const by = ARROWS[e.key]
  if (e.key === 'Enter' || e.key === ' ') chosen.value = chosen.value === id ? '' : id
  else if (by && s) {
    put(id, s.x + by[0], s.y + by[1])
    remember(id)
    settle()
  } else return
  e.preventDefault()
}

/* what lights up: the dot you point at or chose, and everything it is connected to */
const over = ref('')
const lit = computed(() => {
  const id = over.value || chosen.value
  return id && spots.value.has(id)
    ? new Set([id, ...props.lines.filter(l => l.from === id || l.to === id).flatMap(l => [l.from, l.to])])
    : null
})
const dimDot = (d: Dot) => !!lit.value && !lit.value.has(d.id)
const dimLine = (l: Line) => !!lit.value && ![l.from, l.to].includes(over.value || chosen.value)

/* A line goes from edge to edge, and bends when there is one back as well. */
const drawn = computed(() => {
  const both = new Set(props.lines.map(l => l.id))
  return props.lines.flatMap((l, i) => {
    const a = spots.value.get(l.from)
    const b = spots.value.get(l.to)
    if (!a || !b) return []
    const far = Math.hypot(b.x - a.x, b.y - a.y) || 1
    const [ux, uy] = [(b.x - a.x) / far, (b.y - a.y) / far]
    const bend = both.has(`${l.to}>${l.from}`) ? 16 : 0
    const point = (t: number) => {
      const along = R + 4 + (far - 2 * R - 12) * t
      const aside = bend * 4 * t * (1 - t) + bend / 2
      return { x: a.x + ux * along - uy * aside, y: a.y + uy * along + ux * aside }
    }
    const [p, m, q] = [point(0), point(0.5), point(1)]
    // The point of a fading line sits halfway, where you can still see it.
    const t = l.away ? 0.5 : 1
    const [tip, tail] = [point(t), point(t - 0.05)]
    const angle = (Math.atan2(tip.y - tail.y, tip.x - tail.x) * 180) / Math.PI
    return [
      {
        ...l,
        fade: `fade-${i}`,
        path: `M${p.x},${p.y}Q${2 * m.x - (p.x + q.x) / 2},${2 * m.y - (p.y + q.y) / 2} ${q.x},${q.y}`,
        arrow: `translate(${tip.x},${tip.y}) rotate(${angle})`,
        // It fades towards the end that is outside.
        ends: props.dots.find(d => d.id === l.from)?.away ? [q, p] : [p, q],
      },
    ]
  })
})
const INK = { key: 'var(--success)', ticked: 'var(--warning)', been: 'var(--muted-foreground)' }

let watcher: ResizeObserver | undefined
onMounted(() => {
  watcher = new ResizeObserver(([e]) => {
    const { width: w, height: h } = e.contentRect
    if (!w || (w === size.value.w && h === size.value.h)) return
    const turned = w > h !== size.value.w > size.value.h
    size.value = { w, h }
    if (turned) layOut()
    fit()
  })
  watcher.observe(box.value!)
})
onUnmounted(() => {
  watcher?.disconnect()
  sim?.stop()
})
// Only when something was added or is gone, so a daily scan does not move anything.
watch(
  () => JSON.stringify([props.name, props.dots.map(d => [d.id, d.away]), props.lines.map(l => l.id)]),
  () => {
    layOut()
    fit()
  },
  { immediate: true },
)
</script>

<template>
  <div class="relative overflow-hidden rounded-md border bg-background">
    <svg
      ref="box"
      role="group"
      :aria-label="label"
      class="block h-[26rem] w-full touch-none select-none lg:h-[34rem]"
      :class="awake ? 'cursor-grab active:cursor-grabbing' : 'cursor-pointer'"
      @pointerdown="down($event)"
      @pointermove="move"
      @pointerup="up"
      @pointercancel="up"
      @pointerleave="fingers.size || (awake = false)"
      @wheel="wheel"
      @keydown.esc="chosen = ''"
    >
      <defs>
        <linearGradient
          v-for="l in drawn.filter(x => x.away)"
          :id="l.fade"
          :key="l.id"
          gradientUnits="userSpaceOnUse"
          :x1="l.ends[0].x"
          :y1="l.ends[0].y"
          :x2="l.ends[1].x"
          :y2="l.ends[1].y"
        >
          <stop offset="0" :stop-color="INK[l.how]" />
          <stop offset=".45" :stop-color="INK[l.how]" stop-opacity=".75" />
          <stop offset="1" :stop-color="INK[l.how]" stop-opacity="0" />
        </linearGradient>
      </defs>
      <g :transform="`translate(${view.x},${view.y}) scale(${view.k})`">
        <g
          v-for="l in drawn"
          :key="l.id"
          class="transition-opacity"
          :class="dimLine(l) && 'opacity-15'"
          aria-hidden="true"
        >
          <path
            :d="l.path"
            fill="none"
            :stroke="l.away ? `url(#${l.fade})` : INK[l.how]"
            :stroke-width="l.how === 'key' ? 3 : 2"
            :stroke-dasharray="l.how === 'ticked' ? '7 6' : undefined"
          />
          <path d="M1,0L-11,-6L-8,0L-11,6Z" :transform="l.arrow" :fill="INK[l.how]" />
        </g>
        <g
          v-for="d in dots.filter(x => spots.has(x.id))"
          :key="d.id"
          role="button"
          tabindex="0"
          :aria-label="d.name"
          :aria-pressed="chosen === d.id"
          class="group cursor-pointer outline-none transition-opacity"
          :class="dimDot(d) && 'opacity-25'"
          :transform="`translate(${spots.get(d.id)!.x},${spots.get(d.id)!.y})`"
          @pointerdown.stop="down($event, d.id)"
          @pointerenter="$event.pointerType === 'mouse' && (over = d.id)"
          @pointerleave="over = ''"
          @keydown="press($event, d.id)"
        >
          <circle
            :r="R + 5"
            fill="none"
            stroke="var(--ring)"
            stroke-width="3"
            class="opacity-0 group-focus-visible:opacity-100"
            :class="chosen === d.id && 'opacity-100'"
          />
          <circle
            :r="R"
            stroke-width="2"
            :fill="d.type === 'gear' ? 'var(--secondary)' : 'var(--card)'"
            :stroke="d.type === 'key' ? 'var(--warning)' : d.away ? 'var(--input)' : 'var(--primary)'"
            :stroke-dasharray="d.away ? '4 4' : undefined"
          />
          <component
            :is="iconOf(d)"
            :x="-11"
            :y="-11"
            :size="22"
            :color="d.type === 'key' ? 'var(--warning)' : 'var(--foreground)'"
            aria-hidden="true"
          />
          <text
            :y="R + 4 + Math.max(14, 11 / view.k)"
            text-anchor="middle"
            :font-size="Math.max(14, 11 / view.k)"
            fill="var(--foreground)"
            stroke="var(--background)"
            stroke-width="4"
            paint-order="stroke"
            aria-hidden="true"
          >
            {{ short(d.name) }}
          </text>
        </g>
      </g>
    </svg>
    <div class="absolute top-2 right-2 flex gap-1">
      <Button size="icon" variant="secondary" aria-label="Zoom in" title="Zoom in" @click="zoom(1.3)"
        ><ZoomIn
      /></Button>
      <Button size="icon" variant="secondary" aria-label="Zoom out" title="Zoom out" @click="zoom(1 / 1.3)"
        ><ZoomOut
      /></Button>
      <Button size="icon" variant="secondary" aria-label="Show everything" title="Show everything" @click="fit"
        ><Maximize
      /></Button>
      <Button variant="secondary" @click="untangle"><Wand2 />Untangle</Button>
    </div>
  </div>
</template>
