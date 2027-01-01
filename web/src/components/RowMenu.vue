<script setup lang="ts">
// The three dots on a file or folder, with everything you can do to it.
import { EllipsisVertical } from '@lucide/vue'
import {
  DropdownMenuContent,
  DropdownMenuItem,
  DropdownMenuPortal,
  DropdownMenuRoot,
  DropdownMenuTrigger,
} from 'reka-ui'
import { Button } from '@/components/ui/button'

export interface Choice {
  name: string
  icon: any
  run?: () => void
  href?: string
  danger?: boolean
}
defineProps<{ label: string; choices: Choice[] }>()
</script>

<template>
  <DropdownMenuRoot :modal="false">
    <DropdownMenuTrigger as-child
      ><Button type="button" size="icon" variant="ghost" class="relative z-1 shrink-0" :aria-label="label"
        ><EllipsisVertical /></Button
    ></DropdownMenuTrigger>
    <DropdownMenuPortal>
      <DropdownMenuContent
        align="end"
        :side-offset="4"
        :collision-padding="8"
        class="z-50 min-w-48 rounded-lg border bg-popover p-1.5 text-popover-foreground shadow-lg"
      >
        <DropdownMenuItem
          v-for="c in choices"
          :key="c.name"
          :as="c.href ? 'a' : 'div'"
          :href="c.href"
          :download="c.href ? '' : undefined"
          class="flex min-h-10 cursor-pointer items-center gap-3 rounded-md px-3 outline-none select-none data-[highlighted]:bg-accent pointer-coarse:min-h-11"
          :class="c.danger && 'text-destructive'"
          @select="c.run?.()"
          ><component :is="c.icon" class="size-4 shrink-0" />{{ c.name }}</DropdownMenuItem
        >
      </DropdownMenuContent>
    </DropdownMenuPortal>
  </DropdownMenuRoot>
</template>
