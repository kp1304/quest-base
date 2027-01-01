<script setup lang="ts">
// Folders that are on one drive only, so you can say if that matters.
import { Star } from '@lucide/vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { count } from '@/lib/drives'
import { sizeText } from '@/lib/files'
import { useDrivesPage } from './drivesPage'

const { checks, nameOf, open, mark, moreRisk } = useDrivesPage()
</script>

<template>
  <Section
    v-if="checks?.risk.length"
    title="On one drive only"
    description="Photos, videos and documents that would be gone with that drive. Say what matters, and it leaves this list."
  >
    <div class="divided">
      <div
        v-for="r in moreRisk ? checks.risk : checks.risk.slice(0, 8)"
        :key="r.drive + r.path"
        class="flex flex-wrap items-center gap-x-4 gap-y-2 px-2 py-2"
      >
        <div class="min-w-0 flex-1 basis-60">
          <button
            type="button"
            class="rounded-sm text-left underline-offset-4 outline-none wrap-anywhere hover:underline focus-visible:ring-3 focus-visible:ring-ring/50"
            @click="open(r.drive, r.path)"
          >
            {{ r.path || 'Not in a folder' }} <span class="text-muted-foreground">on {{ nameOf(r.drive) }}</span>
          </button>
          <p class="text-sm text-muted-foreground">
            {{
              [
                r.photo && count(r.photo, 'photo', 'photos'),
                r.video && count(r.video, 'video', 'videos'),
                r.document && count(r.document, 'document', 'documents'),
              ]
                .filter(Boolean)
                .join(', ')
            }}, {{ sizeText(r.bytes) }}
          </p>
        </div>
        <div class="flex gap-2">
          <Button
            size="sm"
            variant="secondary"
            :aria-label="`Important: ${r.path}`"
            @click="mark(r.drive, r.path, 'keep')"
            ><Star />Important</Button
          ><Button
            size="sm"
            variant="ghost"
            :aria-label="`Does not matter: ${r.path}`"
            @click="mark(r.drive, r.path, 'skip')"
            >Does not matter</Button
          >
        </div>
      </div>
    </div>
    <Button
      v-if="checks.risk.length > 8"
      size="sm"
      variant="ghost"
      class="mt-2"
      :aria-expanded="moreRisk"
      @click="moreRisk = !moreRisk"
      >{{ moreRisk ? 'Show fewer' : `Show ${checks.risk.length - 8} more` }}</Button
    >
  </Section>
</template>
