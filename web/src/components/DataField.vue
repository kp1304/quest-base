<script setup lang="ts">
// One field, for reading or for typing. Both states use the same box, so nothing moves on Edit.
import type { FieldDef } from '@/lib/fields'
import { computed, useId } from 'vue'
import DateInput from '@/components/DateInput.vue'
import StepsField from '@/components/StepsField.vue'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { Textarea } from '@/components/ui/textarea'
import { cap, repeats } from '@/lib/model'
import { openItem } from '@/lib/route'
import { gear, isHere, nameOf } from '@/lib/store'

const props = defineProps<{ field: FieldDef; editing: boolean; error?: string }>()
defineEmits<{ tick: [index: number, done: boolean] }>()
const value = defineModel<any>({ required: true })
const id = useId()
const options = computed((): [string | number, string][] =>
  props.field.kind === 'gear'
    ? [
        ['', 'Nothing linked'],
        ...gear.value.filter(g => isHere(g) || g.id === value.value).map((g): [string, string] => [g.id, g.name]),
      ]
    : props.field.kind === 'repeat'
      ? [...new Set([0, 1, 2, 3, 6, 12, 24, 36, 60, +value.value || 0])]
          .sort((a, b) => a - b)
          .map(n => [
            n,
            props.field.key === 'every' && props.field.label === 'Renewed for'
              ? n
                ? n % 12
                  ? `${n} month${n > 1 ? 's' : ''}`
                  : `${n / 12} year${n > 12 ? 's' : ''}`
                : 'Not filled in'
              : n
                ? n % 12 || n === 12
                  ? cap(repeats(n))
                  : `Every ${n / 12} years`
                : props.field.label === 'Repeats'
                  ? 'Does not repeat'
                  : 'Never',
          ])
      : props.field.options || [],
)
const text = computed(() => {
  const v = value.value
  const k = props.field.kind
  if (k === 'select' || k === 'repeat') return options.value.find(o => o[0] === v)?.[1] || ''
  return k === 'gear' ? nameOf(v) : v
})
const tall = computed(() => ['note', 'key'].includes(props.field.kind))
const box = computed(
  () =>
    (tall.value ? 'min-h-20 ' : 'min-h-10 pointer-coarse:min-h-11 ') +
    'w-full rounded-md border border-transparent bg-muted/60 px-3 py-2 text-base wrap-anywhere md:text-sm',
)
</script>

<template>
  <Field
    class="gap-1.5"
    :class="
      field.wide ? 'col-span-full' : (field.key.startsWith('spec.') || field.key === 'ssh') && 'max-sm:col-span-full'
    "
    :data-invalid="!!error || undefined"
    :data-field="field.key"
  >
    <component
      :is="field.kind === 'steps' || !editing ? 'span' : FieldLabel"
      :for="editing && field.kind !== 'steps' ? id : undefined"
      class="text-sm leading-snug text-muted-foreground"
      >{{ field.label }}</component
    >
    <StepsField
      v-if="field.kind === 'steps'"
      v-model="value"
      :editing="editing"
      @tick="(i, d) => $emit('tick', i, d)"
    />
    <template v-else-if="editing">
      <NativeSelect v-if="['select', 'gear', 'repeat'].includes(field.kind)" :id="id" v-model="value">
        <option v-for="[v, l] in options" :key="v" :value="v">{{ l }}</option>
      </NativeSelect>
      <Textarea
        v-else-if="field.kind === 'note' || field.kind === 'key'"
        :id="id"
        v-model="value"
        class="min-h-20"
        :class="field.kind === 'key' && 'break-all'"
        :placeholder="field.placeholder"
        :spellcheck="field.kind === 'note'"
        :aria-invalid="!!error || undefined"
        :aria-describedby="error ? id + '-h' : undefined"
      />
      <DateInput
        v-else-if="field.kind === 'date'"
        :id="id"
        v-model="value"
        :aria-invalid="!!error || undefined"
        :aria-describedby="error ? id + '-h' : undefined"
      />
      <Input
        v-else
        :id="id"
        v-model="value"
        :placeholder="field.placeholder"
        :type="field.kind === 'url' ? 'url' : 'text'"
        autocomplete="off"
        :aria-invalid="!!error || undefined"
        :aria-describedby="error ? id + '-h' : undefined"
      />
      <FieldError v-if="error" :id="id + '-h'">{{ error }}</FieldError>
    </template>
    <template v-else>
      <p v-if="!text" :class="box" class="text-muted-foreground">Not set</p>
      <button
        v-else-if="field.kind === 'gear'"
        type="button"
        :class="box"
        class="text-left underline underline-offset-4 outline-none focus-visible:ring-3 focus-visible:ring-ring/50"
        @click="openItem(value)"
      >
        {{ text }}
      </button>
      <a
        v-else-if="field.kind === 'url'"
        :href="value"
        target="_blank"
        rel="noopener"
        :class="box"
        class="underline underline-offset-4"
        >{{ value.replace(/^https?:\/\//, '') }}</a
      >
      <p v-else :class="[box, field.kind === 'note' ? 'whitespace-pre-line' : field.kind === 'key' ? 'break-all' : '']">
        {{ text }}
      </p>
    </template>
  </Field>
</template>
