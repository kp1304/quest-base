<script setup lang="ts">
// A side bar on a computer, a narrow one on a tablet, a bottom bar on a phone. Same pages, same Add button.
import { BadgeCheck, Bell, CalendarDays, Castle, Cpu, Ellipsis, Flag, FolderOpen, KeyRound, Plus, Server, Settings } from '@lucide/vue'
import { computed, ref } from 'vue'
import { Button } from '@/components/ui/button'
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from '@/components/ui/sheet'
import type { Page } from '@/lib/route'
import { goTo, route } from '@/lib/route'
import { app, scans } from '@/lib/store'
import { openDialog } from '@/lib/ui'

const LINKS: { page: Page, name: string, icon: any }[] = [
  { page: 'base', name: 'Base', icon: Castle }, { page: 'quests', name: 'Quests', icon: Flag }, { page: 'gear', name: 'Gear', icon: Cpu },
  { page: 'day', name: 'My day', icon: CalendarDays }, { page: 'files', name: 'Files', icon: FolderOpen }, { page: 'homelab', name: 'Homelab', icon: Server }, { page: 'licences', name: 'Licences', icon: BadgeCheck }, { page: 'upkeep', name: 'Upkeep', icon: Bell }, { page: 'keys', name: 'SSH keys', icon: KeyRound }, { page: 'settings', name: 'Settings', icon: Settings },
]
const more = ref(false), rest = LINKS.slice(3)
const inRest = computed(() => rest.some(l => l.page === route.page))
const dot = (p: Page) => (p === 'homelab' && scans.value.length > 0) || (p === 'settings' && app.passkeys === 0)
const go = (p: Page) => { more.value = false; goTo(p) }
</script>

<template>
  <aside class="sticky top-0 hidden h-dvh w-24 shrink-0 flex-col gap-4 overflow-y-auto bg-sidebar p-2 pt-4 text-sidebar-foreground md:flex xl:w-60 xl:p-4">
    <p class="text-center text-lg leading-tight font-bold xl:px-2 xl:text-left xl:text-2xl">Quest base</p>
    <Button class="max-xl:h-14" @click="openDialog('add')"><Plus />Add</Button>
    <nav aria-label="Pages" class="grid gap-1">
      <a v-for="l in LINKS" :key="l.page" :href="'#/' + l.page" :aria-current="route.page === l.page ? 'page' : undefined" class="relative flex min-h-14 flex-col items-center justify-center gap-1 rounded-md text-center text-xs outline-none xl:min-h-10 xl:flex-row xl:justify-start xl:gap-3 xl:px-3 xl:text-base hover:bg-sidebar-accent focus-visible:ring-3 focus-visible:ring-ring aria-[current=page]:bg-sidebar-accent aria-[current=page]:font-bold" @click.prevent="go(l.page)">
        <component :is="l.icon" class="size-5 opacity-80" />{{ l.name }}<i v-if="dot(l.page)" class="absolute top-2 right-5 size-2.5 rounded-full bg-primary xl:static xl:ml-auto"><span class="sr-only">needs attention</span></i>
      </a>
    </nav>
  </aside>

  <nav aria-label="Pages" class="fixed inset-x-0 bottom-0 z-40 grid grid-cols-5 border-t border-sidebar-border bg-sidebar px-1 pb-[env(safe-area-inset-bottom)] text-sidebar-foreground md:hidden">
    <template v-for="(l, i) in LINKS.slice(0, 3)" :key="l.page">
      <button v-if="i === 2" type="button" class="grid place-items-center outline-none" aria-label="Add" @click="openDialog('add')"><span class="grid size-12 place-items-center rounded-xl bg-primary text-primary-foreground"><Plus class="size-6" /></span></button>
      <a :href="'#/' + l.page" :aria-current="route.page === l.page ? 'page' : undefined" class="grid min-h-15 content-center justify-items-center gap-0.5 rounded-md text-xs opacity-75 outline-none focus-visible:ring-3 focus-visible:ring-ring aria-[current=page]:font-bold aria-[current=page]:opacity-100" @click.prevent="go(l.page)"><component :is="l.icon" class="size-5" />{{ l.name }}</a>
    </template>
    <button type="button" class="relative grid min-h-15 content-center justify-items-center gap-0.5 rounded-md text-xs outline-none focus-visible:ring-3 focus-visible:ring-ring" :class="inRest ? 'font-bold' : 'opacity-75'" @click="more = true"><Ellipsis class="size-5" />More<i v-if="rest.some(l => dot(l.page))" class="absolute top-2 right-4 size-2.5 rounded-full bg-primary" /></button>
  </nav>
  <Sheet v-model:open="more">
    <SheetContent side="bottom" class="gap-0 rounded-t-2xl bg-popover pb-[max(1rem,env(safe-area-inset-bottom))]">
      <SheetHeader><SheetTitle>More</SheetTitle><SheetDescription class="sr-only">Other pages</SheetDescription></SheetHeader>
      <nav aria-label="More pages" class="grid px-2"><a v-for="l in rest" :key="l.page" :href="'#/' + l.page" class="flex min-h-12 items-center gap-3 rounded-md px-3 hover:bg-accent" @click.prevent="go(l.page)"><component :is="l.icon" class="size-5" />{{ l.name }}<i v-if="dot(l.page)" class="ml-auto size-2.5 rounded-full bg-primary" /></a></nav>
    </SheetContent>
  </Sheet>
</template>
