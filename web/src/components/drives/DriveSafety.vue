<script setup lang="ts">
// The 3-2-1 rule for every folder that is marked as important.
import { Check as CheckIcon, Star, X } from '@lucide/vue'
import Section from '@/components/Section.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import type { Check } from '@/lib/drives'
import { count } from '@/lib/drives'
import { useDrivesPage } from './drivesPage'

const { checks, nameOf, open, missing } = useDrivesPage()
const RULES: [keyof Check & ('copies' | 'kinds' | 'away'), string, string][] = [
  ['copies', '3 copies', 'in 3 places'],
  ['kinds', '2 kinds of storage', 'on 2 kinds of storage'],
  ['away', '1 away from home', 'away from home'],
]
</script>

<template>
  <Section
    title="Are your important files safe?"
    description="The 3-2-1 rule: 3 copies, on 2 kinds of storage, with 1 away from home."
  >
    <p v-if="!checks" class="px-2 text-muted-foreground" role="status">Comparing your drives</p>
    <p v-else-if="!checks.checks.length" class="px-2">
      Nothing is marked as important yet. Open a drive, and press the star on a folder you would hate to lose.
    </p>
    <div v-else class="divided">
      <div v-for="c in checks.checks" :key="c.drive + c.path" class="grid gap-2 px-2 py-3">
        <div class="flex flex-wrap items-center gap-x-3 gap-y-1">
          <Star class="size-5 shrink-0 fill-current text-primary" /><button
            type="button"
            class="min-w-0 rounded-sm text-left underline-offset-4 outline-none wrap-anywhere hover:underline focus-visible:ring-3 focus-visible:ring-ring/50"
            @click="open(c.drive, c.path)"
          >
            {{ c.path || 'Everything' }}
            <span class="text-muted-foreground">on {{ nameOf(c.drive) }}</span></button
          ><Badge
            class="ml-auto"
            :variant="c.files && c.good === c.files ? 'success' : c.good ? 'warning' : 'destructive'"
            >{{ !c.files ? 'No files' : c.good === c.files ? 'Safe' : `${count(c.files - c.good)} at risk` }}</Badge
          >
        </div>
        <ul v-if="c.files" class="flex flex-wrap gap-x-5 gap-y-1 text-sm">
          <li
            v-for="[k, l, t] in RULES"
            :key="k"
            class="flex items-center gap-1.5"
            :title="`${c[k]} of ${c.files} files are ${t}`"
          >
            <component
              :is="c[k] === c.files ? CheckIcon : X"
              class="size-4"
              :class="c[k] === c.files ? 'text-success' : 'text-destructive'"
            />{{ l
            }}<span v-if="c[k] !== c.files" class="text-muted-foreground"
              >{{ c[k].toLocaleString('en') }} of {{ c.files.toLocaleString('en') }}</span
            >
          </li>
        </ul>
        <p class="text-sm text-muted-foreground">
          Found on
          {{
            Object.entries(c.on)
              .sort((a, b) => b[1] - a[1])
              .map(([i, n]) => `${nameOf(i)}${n < c.files ? ` (${n.toLocaleString('en')})` : ''}`)
              .join(', ') || 'no drive'
          }}
        </p>
        <template v-if="c.missing.length"
          ><Button
            size="sm"
            variant="ghost"
            class="w-fit px-2"
            :aria-expanded="missing === c.drive + c.path"
            @click="missing = missing === c.drive + c.path ? '' : c.drive + c.path"
            >{{ missing === c.drive + c.path ? 'Hide the files' : 'Which files?' }}</Button
          >
          <ul v-if="missing === c.drive + c.path" class="grid gap-1 pl-2 text-sm">
            <li v-for="f in c.missing" :key="f.path + f.name" class="wrap-anywhere">
              {{ [f.path, f.name].filter(Boolean).join('/') }}
              <span class="text-muted-foreground">on {{ f.copies }} {{ f.copies === 1 ? 'drive' : 'drives' }}</span>
            </li>
            <li v-if="c.files - c.good > c.missing.length" class="text-muted-foreground">
              and {{ (c.files - c.good - c.missing.length).toLocaleString('en') }} more
            </li>
          </ul></template
        >
      </div>
    </div>
  </Section>
</template>
