<script setup lang="ts">
// What is being sent, and what did not work.
import { X } from '@lucide/vue'
import Meter from '@/components/Meter.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { sizeText } from '@/lib/files'
import type { Upload } from './uploads'

defineProps<{ jobs: Upload[] }>()
const emit = defineEmits<{ cancel: [job: Upload] }>()
</script>

<template>
  <Section title="Uploading" :description="jobs.length > 6 ? `${jobs.length} to go` : ''">
    <div class="divided">
      <Item v-for="j in jobs.slice(0, 6)" :key="j.name + j.size" size="sm" class="px-2">
        <ItemContent class="min-w-0"
          ><ItemTitle class="text-base wrap-anywhere">{{ j.name }}</ItemTitle
          ><ItemDescription :class="j.error && 'text-destructive'">{{
            j.error || `${sizeText(j.sent)} of ${sizeText(j.size)}`
          }}</ItemDescription
          ><Meter
            v-if="!j.error"
            class="mt-1"
            :value="j.size ? (j.sent / j.size) * 100 : 0"
            :label="`Sent of ${j.name}`"
        /></ItemContent>
        <ItemActions
          ><Button
            size="icon"
            variant="ghost"
            :aria-label="`${j.error ? 'Hide' : 'Stop'} ${j.name}`"
            @click="emit('cancel', j)"
            ><X /></Button
        ></ItemActions>
      </Item>
    </div>
  </Section>
</template>
