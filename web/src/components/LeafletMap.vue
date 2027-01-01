<script setup lang="ts">
// The map. Its pictures come from OpenStreetMap, straight to your browser: they learn which area
// you look at and this site's address, but never get your points, which are drawn here on top.
import * as L from 'leaflet'
import 'leaflet/dist/leaflet.css'
import { onMounted, onUnmounted, ref, watch } from 'vue'

export interface Pin {
  lat: number
  lon: number
  label: string
  size?: number
  colour?: string
  id?: string
}
const props = withDefaults(defineProps<{ pins: Pin[]; lines?: { lat: number; lon: number }[][]; label: string }>(), {
  lines: () => [],
})
const emit = defineEmits<{ pick: [string] }>()
const box = ref<HTMLElement>()
let map: L.Map | undefined
let layer: L.LayerGroup | undefined
let seen = ''
const draw = () => {
  if (!map || !layer) return
  layer.clearLayers()
  for (const l of props.lines)
    if (l.length > 1)
      L.polyline(
        l.map(p => [p.lat, p.lon]),
        { color: '#d6307f', weight: 3, opacity: 0.7 },
      ).addTo(layer)
  for (const p of props.pins) {
    const m = L.circleMarker([p.lat, p.lon], {
      radius: p.size || 8,
      color: '#1b1632',
      weight: 2,
      fillColor: p.colour || '#ff4d9d',
      fillOpacity: 0.9,
    }).addTo(layer)
    const text = document.createElement('span')
    text.textContent = p.label
    m.bindTooltip(text)
    if (p.id) m.on('click', () => emit('pick', p.id!))
  }
  const all = [...props.pins, ...props.lines.flat()].map(p => [p.lat, p.lon] as [number, number])
  const now = JSON.stringify(all)
  if (all.length && now !== seen) {
    seen = now
    map.fitBounds(L.latLngBounds(all), { padding: [36, 36], maxZoom: 16, animate: false })
  }
}
onMounted(() => {
  map = L.map(box.value!, { zoomControl: true, scrollWheelZoom: true }).setView([-7.2575, 112.7521], 11)
  map.attributionControl.setPrefix(false)
  // OpenStreetMap refuses visitors that do not say which site they come from.
  L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
    maxZoom: 19,
    referrerPolicy: 'origin',
    attribution:
      '&copy; <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noopener">OpenStreetMap</a>',
  }).addTo(map)
  layer = L.layerGroup().addTo(map)
  draw()
})
onUnmounted(() => map?.remove())
watch(() => [props.pins, props.lines], draw, { deep: true })
</script>

<template>
  <div
    ref="box"
    role="region"
    :aria-label="label"
    class="isolate z-0 h-80 w-full overflow-hidden rounded-md bg-muted font-sans lg:h-[28rem]"
  />
</template>
