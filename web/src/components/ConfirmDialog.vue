<script setup lang="ts">
import {
  AlertDialog,
  AlertDialogContent,
  AlertDialogDescription,
  AlertDialogFooter,
  AlertDialogHeader,
  AlertDialogTitle,
} from '@/components/ui/alert-dialog'
import { Button } from '@/components/ui/button'
import { question } from '@/lib/ui'
</script>

<template>
  <AlertDialog :open="!!question" @update:open="$event || question?.answer(false)">
    <AlertDialogContent v-if="question" class="bg-popover">
      <AlertDialogHeader class="text-left">
        <AlertDialogTitle>{{ question.title }}</AlertDialogTitle>
        <AlertDialogDescription>{{ question.text }}</AlertDialogDescription>
      </AlertDialogHeader>
      <AlertDialogFooter class="flex-row flex-wrap justify-start sm:justify-start">
        <Button :variant="question.danger ? 'destructive' : 'default'" @click="question.answer(true)">{{
          question.yes
        }}</Button>
        <Button variant="secondary" @click="question.answer(false)">Cancel</Button>
      </AlertDialogFooter>
    </AlertDialogContent>
  </AlertDialog>
</template>
