import type { Preview } from '@storybook/vue3-vite'
import { defineComponent, h } from 'vue'
import ArtDefs from '@/components/ArtDefs.vue'
import { fixtures } from '@/stories/fixtures'
import { app } from '@/lib/store'
import { setSkin, THEMES } from '@/lib/ui'
import '@/theme.css'

Object.assign(app, { ready: true, mode: 'browser', items: fixtures() })

export default {
  globalTypes: { theme: { description: 'Theme', toolbar: { title: 'Theme', icon: 'paintbrush', items: THEMES.map(t => ({ value: t.id, title: t.name })), dynamicTitle: true } } },
  initialGlobals: { theme: 'neon' },
  decorators: [(story, ctx) => { setSkin(ctx.globals.theme); return defineComponent({ setup: () => () => h('div', [h(ArtDefs), h(story())]) }) }],
  parameters: { layout: 'padded', controls: { expanded: true }, a11y: { test: 'error' } },
} satisfies Preview
