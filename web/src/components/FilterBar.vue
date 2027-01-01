<script setup lang="ts">
import { Search as SearchIcon } from '@lucide/vue'
import { Input } from '@/components/ui/input'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'

defineProps<{ options: [string, string][] }>()
const filter = defineModel<string>('filter', { required: true })
const search = defineModel<string>('search', { required: true })
</script>

<template>
  <div role="search" class="flex flex-wrap items-center gap-3">
    <div class="relative w-full lg:w-64">
      <SearchIcon class="pointer-events-none absolute top-1/2 left-3 size-4 -translate-y-1/2 text-muted-foreground" />
      <Input
        v-model="search"
        type="search"
        placeholder="Search"
        aria-label="Search"
        class="pl-9"
        autocapitalize="none"
        autocorrect="off"
        spellcheck="false"
      />
    </div>
    <ToggleGroup
      v-if="options.length > 1"
      type="single"
      variant="outline"
      aria-label="Filter"
      :spacing="1"
      :model-value="filter"
      class="flex-wrap"
      @update:model-value="$event && (filter = String($event))"
    >
      <ToggleGroupItem
        v-for="[v, l] in options"
        :key="v"
        :value="v"
        class="h-10 bg-card px-3.5 data-[state=on]:border-primary data-[state=on]:bg-primary data-[state=on]:text-primary-foreground pointer-coarse:h-11"
        >{{ l }}</ToggleGroupItem
      >
    </ToggleGroup>
  </div>
</template>
