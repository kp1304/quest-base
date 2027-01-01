<script setup lang="ts">
// One contact: read it, or change it.
import { Pencil, Trash2 } from '@lucide/vue'
import { ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import ContactForm from '@/components/contacts/ContactForm.vue'
import ContactView from '@/components/contacts/ContactView.vue'
import { Button } from '@/components/ui/button'
import type { Contact } from '@/lib/contacts'

const props = defineProps<{ contact: Contact; groups: string[]; isNew: boolean; busy: boolean }>()
const emit = defineEmits<{ close: []; save: [c: Contact]; remove: [] }>()
const editing = ref(props.isNew)
</script>

<template>
  <AppDialog open :title="isNew ? 'New contact' : contact.name" @close="emit('close')">
    <ContactForm v-if="editing" :contact="contact" :groups="groups" @save="emit('save', $event)" />
    <ContactView v-else :contact="contact" />
    <template #footer>
      <template v-if="editing"
        ><Button type="submit" form="contact" :disabled="busy">Save</Button
        ><Button type="button" variant="secondary" @click="isNew ? emit('close') : (editing = false)">Cancel</Button
        ><Button v-if="!isNew" type="button" variant="destructive" class="ml-auto" @click="emit('remove')"
          ><Trash2 />Delete</Button
        ></template
      >
      <template v-else
        ><Button type="button" @click="editing = true"><Pencil />Edit</Button
        ><Button type="button" variant="secondary" @click="emit('close')">Close</Button></template
      >
    </template>
  </AppDialog>
</template>
