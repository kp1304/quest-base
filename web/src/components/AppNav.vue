<script setup lang="ts">
// The same groups everywhere: a side bar that folds to icons, and on a phone three large tabs plus Add.
import {
  Bell,
  Bot,
  CalendarDays,
  Castle,
  Clapperboard,
  ContactRound,
  Cpu,
  ExternalLink,
  Flag,
  FolderOpen,
  HardDrive,
  KeyRound,
  ListTodo,
  MessageCircle,
  Newspaper,
  Package,
  PanelLeftClose,
  PanelLeftOpen,
  Plus,
  Server,
  Settings,
} from '@lucide/vue'
import { computed, onMounted, onUnmounted, ref } from 'vue'
import AreaSwitch from '@/components/AreaSwitch.vue'
import { Button } from '@/components/ui/button'
import { Sheet, SheetContent, SheetDescription, SheetHeader, SheetTitle } from '@/components/ui/sheet'
import { keep, kept } from '@/lib/keep'
import type { Page } from '@/lib/route'
import { goTo, href, route } from '@/lib/route'
import { app, scans } from '@/lib/store'
import { openDialog } from '@/lib/ui'

interface Link {
  page: Page
  name: string
  icon: any
}
const HOME: Link = { page: 'base', name: 'Base', icon: Castle }
const GROUPS: { name: string; icon: any; links: Link[] }[] = [
  {
    name: 'Plan',
    icon: ListTodo,
    links: [
      { page: 'quests', name: 'Quests', icon: Flag },
      { page: 'day', name: 'My day', icon: CalendarDays },
      { page: 'upkeep', name: 'Upkeep', icon: Bell },
      { page: 'news', name: 'News', icon: Newspaper },
      { page: 'chat', name: 'Chat', icon: MessageCircle },
    ],
  },
  {
    name: 'Things',
    icon: Package,
    links: [
      { page: 'gear', name: 'Gear', icon: Cpu },
      { page: 'servers', name: 'Servers', icon: Server },
      { page: 'keys', name: 'SSH keys', icon: KeyRound },
      { page: 'files', name: 'Files', icon: FolderOpen },
      { page: 'drives', name: 'Drives', icon: HardDrive },
      { page: 'videos', name: 'Videos', icon: Clapperboard },
      { page: 'contacts', name: 'Contacts', icon: ContactRound },
      { page: 'settings', name: 'Settings', icon: Settings },
    ],
  },
]
const SIDE: { name: string; links: Link[] }[] = [
  { name: '', links: [HOME] },
  GROUPS[0],
  { ...GROUPS[1], links: GROUPS[1].links.slice(0, -1) },
  { name: '', links: GROUPS[1].links.slice(-1) },
]
const open = ref('')
const group = computed(() => GROUPS.find(g => g.name === open.value))
const dot = (p: Page) => (p === 'servers' && scans.value.length > 0) || (p === 'settings' && app.passkeys === 0)
const go = (p: Page) => {
  open.value = ''
  goTo(p)
}

// Wide on a large screen and folded on a small one, until you choose. The choice is kept on this device.
const KEY = 'quest-sidebar'
const big = matchMedia('(min-width: 80rem)')
const large = ref(big.matches)
const choice = ref(kept(KEY))
const wide = computed(() => (choice.value ? choice.value === 'wide' : large.value))
const fold = () => {
  choice.value = wide.value ? 'icons' : 'wide'
  keep(KEY, choice.value)
}
const watchSize = (e: MediaQueryListEvent) => {
  large.value = e.matches
}
onMounted(() => big.addEventListener('change', watchSize))
onUnmounted(() => big.removeEventListener('change', watchSize))
</script>

<template>
  <aside
    class="sticky top-0 hidden h-dvh shrink-0 flex-col gap-4 overflow-x-hidden overflow-y-auto bg-sidebar py-4 text-sidebar-foreground md:flex"
    :class="wide ? 'w-60 px-4' : 'w-18 px-3'"
  >
    <div class="flex items-center justify-between gap-2" :class="!wide && 'justify-center'">
      <p v-if="wide" class="px-2 text-2xl leading-tight font-bold">Quest base</p>
      <button
        type="button"
        class="grid size-10 shrink-0 place-items-center rounded-md outline-none hover:bg-sidebar-accent focus-visible:ring-3 focus-visible:ring-ring"
        :aria-label="wide ? 'Fold the side bar' : 'Unfold the side bar'"
        :aria-expanded="wide"
        :title="wide ? 'Fold' : 'Unfold'"
        @click="fold"
      >
        <component :is="wide ? PanelLeftClose : PanelLeftOpen" class="size-5" />
      </button>
    </div>
    <AreaSwitch :small="!wide" />
    <Button
      :size="wide ? 'default' : 'icon'"
      :class="!wide && 'size-12'"
      :title="wide ? undefined : 'Add'"
      @click="openDialog('add')"
      ><Plus /><span :class="!wide && 'sr-only'">Add</span></Button
    >
    <nav aria-label="Pages" class="grid gap-3">
      <div
        v-for="(g, i) in SIDE"
        :key="i"
        class="grid gap-1"
        :class="!wide && i > 0 && 'border-t border-sidebar-border pt-3'"
      >
        <p v-if="wide && g.name" class="px-3 pt-1 text-sm opacity-75">{{ g.name }}</p>
        <a
          v-for="l in g.links"
          :key="l.page"
          :href="href(l.page)"
          :title="wide ? undefined : l.name"
          :aria-current="route.page === l.page ? 'page' : undefined"
          class="relative flex items-center rounded-md outline-none hover:bg-sidebar-accent focus-visible:ring-3 focus-visible:ring-ring aria-[current=page]:bg-sidebar-accent aria-[current=page]:font-bold"
          :class="wide ? 'min-h-10 gap-3 px-3' : 'min-h-12 justify-center'"
          @click.prevent="go(l.page)"
        >
          <component :is="l.icon" class="shrink-0 opacity-80" :class="wide ? 'size-5' : 'size-6'" /><span
            :class="!wide && 'sr-only'"
            >{{ l.name }}</span
          ><i
            v-if="dot(l.page)"
            class="size-2.5 rounded-full bg-primary"
            :class="wide ? 'ml-auto' : 'absolute top-2 right-2'"
            ><span class="sr-only">needs attention</span></i
          >
        </a>
        <a
          v-if="g.name === 'Plan' && app.chat"
          :href="app.chat"
          target="_blank"
          rel="noopener noreferrer"
          :title="wide ? undefined : 'Open WebUI, in a new tab'"
          class="flex items-center rounded-md outline-none hover:bg-sidebar-accent focus-visible:ring-3 focus-visible:ring-ring"
          :class="wide ? 'min-h-10 gap-3 px-3' : 'min-h-12 justify-center'"
        >
          <Bot class="shrink-0 opacity-80" :class="wide ? 'size-5' : 'size-6'" /><span :class="!wide && 'sr-only'"
            >Open WebUI<span class="sr-only">, opens in a new tab</span></span
          ><ExternalLink v-if="wide" class="ml-auto size-4 opacity-60" />
        </a>
      </div>
    </nav>
  </aside>

  <nav
    aria-label="Pages"
    class="fixed inset-x-0 bottom-0 z-40 grid grid-cols-4 items-center border-t border-sidebar-border bg-sidebar px-2 pb-[env(safe-area-inset-bottom)] text-sidebar-foreground md:hidden"
  >
    <a
      :href="href('base')"
      :aria-current="route.page === 'base' ? 'page' : undefined"
      class="grid min-h-16 content-center justify-items-center gap-1 rounded-md text-sm opacity-80 outline-none focus-visible:ring-3 focus-visible:ring-ring aria-[current=page]:font-bold aria-[current=page]:opacity-100"
      @click.prevent="go('base')"
      ><Castle class="size-6" />Base</a
    >
    <button
      v-for="g in GROUPS"
      :key="g.name"
      type="button"
      aria-haspopup="dialog"
      :aria-expanded="open === g.name"
      class="relative grid min-h-16 content-center justify-items-center gap-1 rounded-md text-sm outline-none focus-visible:ring-3 focus-visible:ring-ring"
      :class="g.links.some(l => l.page === route.page) ? 'font-bold' : 'opacity-80'"
      @click="open = g.name"
    >
      <component :is="g.icon" class="size-6" />{{ g.name
      }}<i
        v-if="g.links.some(l => dot(l.page))"
        class="absolute top-2 left-[calc(50%+.75rem)] size-2.5 rounded-full bg-primary"
        ><span class="sr-only">needs attention</span></i
      >
    </button>
    <button
      type="button"
      class="grid min-h-16 place-items-center rounded-md outline-none focus-visible:ring-3 focus-visible:ring-ring"
      aria-label="Add"
      @click="openDialog('add')"
    >
      <span class="grid h-12 w-16 place-items-center rounded-xl bg-primary text-primary-foreground"
        ><Plus class="size-7"
      /></span>
    </button>
  </nav>
  <Sheet :open="!!open" @update:open="$event || (open = '')">
    <SheetContent side="bottom" class="gap-0 rounded-t-2xl bg-popover pb-[max(1rem,env(safe-area-inset-bottom))]">
      <SheetHeader
        ><SheetTitle class="text-xl">{{ group?.name }}</SheetTitle
        ><SheetDescription class="sr-only">Choose a page</SheetDescription></SheetHeader
      >
      <nav v-if="group" :aria-label="group.name" class="grid grid-cols-2 gap-3 px-4 pb-2">
        <a
          v-for="l in group.links"
          :key="l.page"
          :href="href(l.page)"
          :aria-current="route.page === l.page ? 'page' : undefined"
          class="relative flex min-h-16 items-center gap-3 rounded-lg bg-secondary px-4 text-secondary-foreground outline-none focus-visible:ring-3 focus-visible:ring-ring aria-[current=page]:font-bold aria-[current=page]:ring-2 aria-[current=page]:ring-primary"
          @click.prevent="go(l.page)"
          ><component :is="l.icon" class="size-6 shrink-0" />{{ l.name
          }}<i v-if="dot(l.page)" class="ml-auto size-2.5 shrink-0 rounded-full bg-primary"
            ><span class="sr-only">needs attention</span></i
          ></a
        >
        <a
          v-if="group.name === 'Plan' && app.chat"
          :href="app.chat"
          target="_blank"
          rel="noopener noreferrer"
          class="flex min-h-16 items-center gap-3 rounded-lg bg-secondary px-4 text-secondary-foreground outline-none focus-visible:ring-3 focus-visible:ring-ring"
          @click="open = ''"
          ><Bot class="size-6 shrink-0" />Open WebUI<span class="sr-only">, opens in a new tab</span
          ><ExternalLink class="ml-auto size-4 shrink-0 opacity-60"
        /></a>
      </nav>
    </SheetContent>
  </Sheet>
</template>
