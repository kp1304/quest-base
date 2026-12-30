<script setup lang="ts">
import { city } from '@/lib/art'
import { skin } from '@/lib/ui'
</script>

<template>
  <svg v-if="skin === 'neon'" class="absolute inset-x-0 top-0 h-52 w-full" viewBox="0 0 3200 400" preserveAspectRatio="xMidYMax slice" aria-hidden="true" v-html="city()" />
</template>
