// The middle of the dashboard, with the made-up items. News needs the server, so it is not here.
import type { Meta, StoryObj } from '@storybook/vue3-vite'
import NeedsYou from '@/components/NeedsYou.vue'
import QuestsTop from '@/components/QuestsTop.vue'
import Today from '@/components/Today.vue'

export default { title: 'Dashboard' } satisfies Meta

export const WhatNeedsYou: StoryObj = {
  render: () => ({ components: { NeedsYou }, template: '<div class="max-w-xl"><NeedsYou /></div>' }),
}
export const Quests: StoryObj = {
  render: () => ({ components: { QuestsTop }, template: '<div class="max-w-xl"><QuestsTop /></div>' }),
}
export const Middle: StoryObj = { render: () => ({ components: { Today }, template: '<Today />' }) }
