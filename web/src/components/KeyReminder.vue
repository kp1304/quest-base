<script setup lang="ts">
// Offers a yearly reminder for SSH keys that have none.
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { quietKeys, remindKeys } from '@/lib/store'
</script>

<template>
  <Item v-if="quietKeys.length" variant="outline" class="bg-card">
    <ItemContent
      ><ItemTitle class="text-base"
        >{{ quietKeys.length }} SSH {{ quietKeys.length > 1 ? 'keys have' : 'key has' }} no reminder</ItemTitle
      ><ItemDescription class="line-clamp-none"
        >Look at them once a year: is each one still in use, and is it time for a new one? You can change this per
        key.</ItemDescription
      ></ItemContent
    >
    <ItemActions><Button variant="secondary" @click="remindKeys">Remind me yearly</Button></ItemActions>
  </Item>
</template>
