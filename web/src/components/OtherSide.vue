<script setup lang="ts">
// Shown while searching, when the other side has matches too.
import { ArrowLeftRight } from '@lucide/vue'
import { Button } from '@/components/ui/button'
import { AREAS } from '@/lib/model'
import { area, goSide } from '@/lib/route'

defineProps<{ count: number }>()
</script>

<template>
  <Button v-if="count" variant="secondary" class="w-fit" @click="goSide(area === 'work' ? 'personal' : 'work')"
    ><ArrowLeftRight />{{ count }} more under {{ AREAS[area === 'work' ? 'personal' : 'work'] }}</Button
  >
</template>
