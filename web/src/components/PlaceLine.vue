<script setup lang="ts">
// On which drive something is, and whether you can open it now or have to plug the drive in first.
import { Plug, Unplug } from '@lucide/vue'
import type { Drive } from '@/lib/drives'
import { computerName, fullName, homeOf } from '@/lib/drives'

defineProps<{ drive: Drive }>()
</script>

<template>
  <span class="flex items-start gap-1.5"
    ><component
      :is="drive.here ? Plug : Unplug"
      class="mt-0.5 size-4 shrink-0"
      :class="drive.here ? 'text-success' : 'text-warning'"
    /><span class="min-w-0 wrap-anywhere"
      ><b class="font-bold text-foreground">{{ fullName(drive) }}</b
      >,
      {{
        drive.here
          ? !drive.host
            ? 'online'
            : drive.kind === 'internal'
              ? 'on now'
              : `connected to ${computerName(drive.host)}`
          : `not here now${drive.place ? `. It is kept in: ${drive.place}` : drive.host && !homeOf(drive) ? `. Last seen in ${computerName(drive.host)}` : ''}`
      }}</span
    ></span
  >
</template>
