<script setup lang="ts">
// The picture of a drive: what it is made of, or the cloud it belongs to.
import { HardDrive } from '@lucide/vue'
import { computed } from 'vue'
import Art from '@/components/Art.vue'
import type { Drive } from '@/lib/drives'
import { lookOf } from '@/lib/drives'
import { iconStyle } from '@/lib/ui'

const props = defineProps<{ drive: Drive }>()
const look = computed(() => lookOf(props.drive))
const ART: Record<string, string> = { nvme: 'nvme', ssd: 'ssd', hdd: 'hdd', flash: 'usb', nas: 'storage', card: 'card' }
</script>

<template>
  <svg
    v-if="look === 'nextcloud'"
    viewBox="0 0 120 90"
    fill="none"
    stroke="#1a8fe0"
    stroke-width="9"
    aria-hidden="true"
  >
    <circle cx="60" cy="45" r="20" />
    <circle cx="23" cy="45" r="12" />
    <circle cx="97" cy="45" r="12" />
  </svg>
  <svg v-else-if="look === 'google'" viewBox="0 0 120 90" aria-hidden="true">
    <path fill="#1fa463" d="M46 8H60L38 82 24 74 18 63Z" />
    <path fill="#fbbc04" d="M46 8H74L103 60H75Z" />
    <path fill="#1fa463" d="M46 8L60 34 32 84 17 60Z" />
    <path fill="#4285f4" d="M46 60H103L89 84H32Z" />
  </svg>
  <svg v-else-if="look === 'onedrive'" viewBox="0 0 120 90" aria-hidden="true">
    <path fill="#1469bf" d="M34 74A21 21 0 0 1 32 32 27 27 0 0 1 80 26L58 74Z" />
    <path fill="#33a4ee" d="M40 74A20 20 0 0 1 44 42Q60 36 72 48A20 20 0 0 1 92 36 19 19 0 0 1 94 74Z" />
  </svg>
  <svg v-else-if="look === 'dropbox'" viewBox="0 0 120 90" fill="#2f7bff" aria-hidden="true">
    <path
      d="M38 8L60 22 38 36 16 22ZM82 8L104 22 82 36 60 22ZM38 36L60 50 38 64 16 50ZM82 36L104 50 82 64 60 50ZM60 55L82 69 60 83 38 69Z"
    />
  </svg>
  <svg v-else-if="look === 'icloud' || (!look && drive.kind === 'cloud')" viewBox="0 0 120 90" aria-hidden="true">
    <path fill="#5bb8f5" d="M34 74A20 20 0 0 1 32 34 28 28 0 0 1 84 32 21 21 0 0 1 88 74Z" />
  </svg>
  <Art v-else-if="ART[look]" :name="ART[look]" />
  <Art v-else-if="iconStyle !== 'drawn'" name="disk" />
  <HardDrive v-else :stroke-width="1.5" class="text-muted-foreground" aria-hidden="true" />
</template>
