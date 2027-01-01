<script setup lang="ts">
// The sites you follow, the ones that were found for you, and a box to add another.
import { Plus, X } from '@lucide/vue'
import AppDialog from '@/components/AppDialog.vue'
import type { Sites } from '@/components/news/sites'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import type { NewsState } from '@/lib/news'

const props = defineProps<{ state: NewsState; sites: Sites }>()
const emit = defineEmits<{ close: [] }>()
const { url, error, busy, fitting, others, offers, add, addAll, addOrFind, noSite, drop } = props.sites
</script>

<template>
  <AppDialog
    open
    title="Sites"
    description="Type the address of a site, such as kompas.com, or what it should be about. A subject is searched at Feedly."
    @close="emit('close')"
  >
    <form class="flex items-start gap-2" novalidate @submit.prevent="addOrFind">
      <Field :data-invalid="!!error || undefined" class="gap-1.5"
        ><FieldLabel for="site" class="sr-only">Address or subject</FieldLabel
        ><Input
          id="site"
          v-model="url"
          placeholder="kompas.com, or: space games"
          autocapitalize="none"
          autocomplete="off"
          spellcheck="false"
          :aria-invalid="!!error || undefined"
        /><FieldError v-if="error">{{ error }}</FieldError></Field
      >
      <Button type="submit" :disabled="!!busy || !url.trim()">{{ busy ? 'Looking…' : 'Find' }}</Button>
    </form>
    <section v-if="offers" class="grid gap-2">
      <div class="flex flex-wrap items-center justify-between gap-2">
        <h3 class="font-bold">For what you like</h3>
        <Button v-if="fitting.length > 1" type="button" size="sm" :disabled="!!busy" @click="addAll"
          ><Plus />{{ busy.startsWith('Adding ') ? busy : `Add these ${fitting.length}` }}</Button
        >
      </div>
      <div v-if="fitting.length" class="flex flex-wrap gap-2">
        <Button
          v-for="i in fitting"
          :key="i.url"
          type="button"
          size="sm"
          variant="secondary"
          :disabled="!!busy"
          :title="i.about"
          @click="add(i.url, i.name)"
          ><Plus />{{ i.name }}</Button
        >
      </div>
      <template v-if="state.sites.length">
        <p class="text-sm text-muted-foreground">Found for you, and its feed works.</p>
        <div class="divided">
          <Item v-for="s in state.sites" :key="s.id" size="sm" class="px-0"
            ><ItemContent class="min-w-0"
              ><ItemTitle class="text-base wrap-anywhere">{{ s.name }}</ItemTitle
              ><ItemDescription class="wrap-anywhere"
                >For “{{ s.topic }}”, {{ s.url.replace(/^https?:\/\/(www\.)?/, '').split('/')[0]
                }}<template v-if="s.about">. {{ s.about }}</template></ItemDescription
              ></ItemContent
            ><ItemActions
              ><Button
                type="button"
                size="sm"
                variant="secondary"
                :disabled="!!busy"
                :aria-label="`Add ${s.name}`"
                @click="add(s.url, s.name)"
                >{{ busy === s.url ? 'Adding…' : 'Add' }}</Button
              ><Button type="button" size="icon" variant="ghost" :aria-label="`Not ${s.name}`" @click="noSite(s.id)"
                ><X /></Button></ItemActions
          ></Item>
        </div>
      </template>
    </section>
    <h3 v-if="offers && state.feeds.length" class="-mb-2 font-bold">Sites you follow</h3>
    <div v-if="state.feeds.length" class="divided">
      <Item v-for="f in state.feeds" :key="f.id" size="sm" class="px-0"
        ><ItemContent class="min-w-0"
          ><ItemTitle class="text-base wrap-anywhere">{{ f.name }}</ItemTitle
          ><ItemDescription class="line-clamp-none wrap-anywhere" :class="f.error && 'text-destructive'">{{
            f.error
              ? `${f.error}. It is tried again every 15 minutes.`
              : !f.has
                ? 'Nothing new there in the last three weeks.'
                : f.url.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, '')
          }}</ItemDescription></ItemContent
        ><ItemActions
          ><Button
            type="button"
            size="icon"
            variant="ghost"
            :aria-label="`Remove ${f.name}`"
            @click="drop(f.id, f.name)"
            ><X /></Button></ItemActions
      ></Item>
    </div>
    <section v-if="others.length" class="grid gap-2">
      <h3 class="font-bold">{{ offers ? 'Other ideas' : 'Ideas' }}</h3>
      <div class="flex flex-wrap gap-2">
        <Button
          v-for="i in others"
          :key="i.url"
          type="button"
          size="sm"
          variant="secondary"
          :disabled="!!busy"
          :title="i.about"
          @click="add(i.url, i.name)"
          ><Plus />{{ i.name }}</Button
        >
      </div>
    </section>
    <template #footer><Button type="button" variant="secondary" @click="emit('close')">Close</Button></template>
  </AppDialog>
</template>
