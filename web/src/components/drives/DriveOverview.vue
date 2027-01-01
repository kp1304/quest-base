<script setup lang="ts">
// Every drive, and below that how safe your important files are.
import { RefreshCw, ShieldCheck } from '@lucide/vue'
import { computed } from 'vue'
import Art from '@/components/Art.vue'
import DriveCard from '@/components/DriveCard.vue'
import { Button } from '@/components/ui/button'
import { groupsOf } from '@/lib/drives'
import { dayOf } from '@/lib/model'
import { app, hostHere } from '@/lib/store'
import { openDialog } from '@/lib/ui'
import DriveRisk from './DriveRisk.vue'
import DriveSafety from './DriveSafety.vue'
import { useDrivesPage } from './drivesPage'

const { state, open, editing, bringBack } = useDrivesPage()
const groups = computed(() => groupsOf(state.value?.drives || []))
/** Computers that could list their drives by themselves, but don't yet. */
const lazy = computed(() =>
  app.helpers.filter(h => hostHere(h.host) && !state.value?.auto.includes(h.host)).map(h => h.host),
)
</script>

<template>
  <template v-if="state">
    <section v-for="g in groups" :key="g.id" class="grid gap-2" :aria-labelledby="g.id">
      <div class="flex items-center gap-3">
        <Art :name="g.art" class="h-8 w-10 shrink-0" />
        <h2 :id="g.id" class="min-w-0 text-lg font-bold wrap-anywhere">{{ g.name }}</h2>
        <p v-if="g.host" class="flex items-center gap-1.5 text-sm text-muted-foreground">
          <i class="size-2.5 shrink-0 rounded-full" :class="g.on ? 'bg-success' : 'bg-muted-foreground'" />{{
            g.on ? 'On now' : `Last seen ${dayOf(g.seen)}`
          }}
        </p>
      </div>
      <div class="fluid-grid gap-4 [--min:19rem]">
        <DriveCard v-for="d in g.drives" :key="d.id" :drive="d" :on="g.on" @open="open(d.id)" @edit="editing = d.id" />
      </div>
    </section>

    <p class="flex flex-wrap items-center gap-x-3 gap-y-2 text-sm text-muted-foreground">
      <span v-if="state.auto.filter(hostHere).length"
        >New drives are listed by themselves on {{ state.auto.filter(hostHere).join(', ') }}.</span
      ><Button v-if="lazy.length" size="sm" variant="secondary" @click="openDialog('drive')"
        >Do that on {{ lazy.join(', ') }} too</Button
      >
    </p>
    <DriveSafety />
    <DriveRisk />
    <p class="flex items-start gap-2 text-sm text-muted-foreground">
      <ShieldCheck class="mt-0.5 size-4 shrink-0" />Files count as the same when their name and size match. Two folders
      on one disk count as one copy. A ghost, which is only a name with its contents in a cloud, does not count. This
      page only looks: your files stay where they are, and nothing in them is sent.
    </p>
    <p v-if="state.removed.length" class="flex flex-wrap items-center gap-2 text-sm text-muted-foreground">
      Removed:
      <Button
        v-for="d in state.removed"
        :key="d.id"
        size="sm"
        variant="ghost"
        :aria-label="`Bring back ${d.name}`"
        @click="bringBack(d.id)"
        ><RefreshCw />{{ d.name }}</Button
      >
    </p>
  </template>
</template>
