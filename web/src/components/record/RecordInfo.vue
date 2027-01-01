<script setup lang="ts">
// What the panel says about an item besides its own fields: reminders, updates, and what belongs to it.
import { BellRing, RefreshCw } from '@lucide/vue'
import CopyField from '@/components/CopyField.vue'
import ItemRow from '@/components/ItemRow.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import type { Row } from '@/lib/model'
import { cap, NUDGE_TEXT, nudgeDates, today } from '@/lib/model'
import { newItem } from '@/lib/route'
import { howToUpdate, setOff, updateText } from '@/lib/servers'
import { nameOf } from '@/lib/store'
import { openDialog } from '@/lib/ui'

/** `linked` is everything that belongs to this machine. */
defineProps<{ id: string; item: any; linked: Row[] }>()
</script>

<template>
  <p v-if="nudgeDates(item).length" class="flex items-start gap-2 text-sm text-muted-foreground">
    <BellRing class="mt-0.5 size-4 shrink-0" />Your base reminds you {{ NUDGE_TEXT }} before, on the dashboard:
    {{
      nudgeDates(item)
        .filter(d => d >= today())
        .join(', ') || 'all of them have passed'
    }}.
  </p>
  <section v-if="item.t === 'key' && item.every" class="grid gap-2">
    <h3 class="text-lg font-bold">How to replace it</h3>
    <p>
      The helper on {{ nameOf(item.asset) || 'that device' }} can make a new key and put it everywhere this one opens.
    </p>
    <Button type="button" variant="secondary" class="w-fit" @click="openDialog('renew', item.asset)"
      ><RefreshCw />Show me how</Button
    >
    <p class="text-sm text-muted-foreground">
      Still in use and safe? Press Checked today, and the reminder starts again.
    </p>
  </section>

  <section v-if="item.updates" class="grid gap-2">
    <h3 class="text-lg font-bold">Updates</h3>
    <p>
      {{ cap(updateText(item)) || 'Nothing is waiting.'
      }}<template v-if="item.scanned"> Looked at on {{ item.scanned }}.</template>
    </p>
    <template v-if="item.updates.all">
      <CopyField
        v-if="howToUpdate(item).command"
        :label="`To install them, paste this in a terminal on ${item.name}`"
        :text="howToUpdate(item).command!"
      />
      <p class="text-sm text-muted-foreground">{{ howToUpdate(item).text }} Afterwards, press Scan now.</p>
    </template>
    <details v-if="item.updates.names.length" class="text-sm">
      <summary class="w-fit cursor-pointer rounded-sm outline-none focus-visible:ring-3 focus-visible:ring-ring">
        Which ones
      </summary>
      <p class="mt-2 max-h-48 overflow-y-auto wrap-anywhere text-muted-foreground" tabindex="0">
        {{ item.updates.names.join(', ')
        }}<template v-if="item.updates.all > item.updates.names.length">
          and {{ item.updates.all - item.updates.names.length }} more</template
        >
      </p>
    </details>
  </section>
  <label
    v-if="item.t === 'service' && ['stopped', 'failed'].includes(item.state)"
    class="flex min-h-10 items-center gap-3"
    ><Checkbox :model-value="!!item.off" @update:model-value="setOff({ id: id, ...item } as Row, !!$event)" />It is off
    on purpose</label
  >

  <section v-if="item.t === 'asset'" class="grid gap-2">
    <h3 class="text-lg font-bold">On this machine</h3>
    <div v-if="linked.length" class="-mx-2 divided">
      <ItemRow v-for="x in linked" :key="x.id" :item="x" show-type />
    </div>
    <p v-else class="text-muted-foreground">No reminders, services or keys linked yet.</p>
    <Button type="button" variant="secondary" size="sm" class="w-fit" @click="newItem('upkeep', { asset: id })"
      >Add a reminder</Button
    >
  </section>
</template>
