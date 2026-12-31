<script setup lang="ts">
// Shown while searching, when the other side has matches too.
import { ArrowLeftRight } from '@lucide/vue'
import { Button } from '@/components/ui/button'
import { AREAS } from '@/lib/model'
import { area, setArea } from '@/lib/ui'

defineProps<{ count: number }>()
</script>

<template>
  <Button v-if="count" variant="secondary" class="w-fit" @click="setArea(area === 'work' ? 'personal' : 'work')"><ArrowLeftRight />{{ count }} more under {{ AREAS[area === 'work' ? 'personal' : 'work'] }}</Button>
</template>
