<script setup lang="ts">
import { onMounted, watch } from 'vue'
import AppNav from '@/components/AppNav.vue'
import AreaSwitch from '@/components/AreaSwitch.vue'
import ArtDefs from '@/components/ArtDefs.vue'
import ConfirmDialog from '@/components/ConfirmDialog.vue'
import AddDialog from '@/components/dialogs/AddDialog.vue'
import PlaceDialog from '@/components/dialogs/PlaceDialog.vue'
import TrackDialog from '@/components/dialogs/TrackDialog.vue'
import WatchDialog from '@/components/dialogs/WatchDialog.vue'
import ComputerDialog from '@/components/dialogs/ComputerDialog.vue'
import DailyDialog from '@/components/dialogs/DailyDialog.vue'
import PhoneDialog from '@/components/dialogs/PhoneDialog.vue'
import ReviewDialog from '@/components/dialogs/ReviewDialog.vue'
import ScanDialog from '@/components/dialogs/ScanDialog.vue'
import SshDialog from '@/components/dialogs/SshDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import JobList from '@/components/JobList.vue'
import RecordPanel from '@/components/RecordPanel.vue'
import { Toaster } from '@/components/ui/sonner'
import { route } from '@/lib/route'
import { app, sideOf, start } from '@/lib/store'
import { area, setArea, ui } from '@/lib/ui'
import BasePage from '@/pages/BasePage.vue'
import ContactsPage from '@/pages/ContactsPage.vue'
import DayPage from '@/pages/DayPage.vue'
import DrivesPage from '@/pages/DrivesPage.vue'
import FilesPage from '@/pages/FilesPage.vue'
import HomelabPage from '@/pages/HomelabPage.vue'
import ListPage from '@/pages/ListPage.vue'
import SettingsPage from '@/pages/SettingsPage.vue'
import SortPage from '@/pages/SortPage.vue'
import SignInPage from '@/pages/SignInPage.vue'
import UpkeepPage from '@/pages/UpkeepPage.vue'

onMounted(start)
// Opening something from the dashboard, or from a link, takes you to its side.
watch([() => route.id, () => app.ready], () => { const s = sideOf(app.items[route.id]); if (['personal', 'work'].includes(s) && s !== area.value) setArea(s) })
const SWITCHED = ['quests', 'upkeep', 'gear', 'homelab']
</script>

<template>
  <ArtDefs />
  <SignInPage v-if="app.signedOut" :passkeys="app.hasPasskeys" />
  <div v-else class="flex min-h-dvh">
    <AppNav />
    <main class="min-w-0 flex-1 p-4 pb-28 md:p-6 2xl:p-8">
      <div>
        <JobList />
        <AreaSwitch v-if="app.ready && SWITCHED.includes(route.page)" class="mb-4 md:hidden" />
        <template v-if="app.ready">
          <BasePage v-if="route.page === 'base'" />
          <DayPage v-else-if="route.page === 'day'" />
          <ContactsPage v-else-if="route.page === 'contacts'" />
          <DrivesPage v-else-if="route.page === 'drives'" />
          <FilesPage v-else-if="route.page === 'files'" />
          <HomelabPage v-else-if="route.page === 'homelab'" />
          <UpkeepPage v-else-if="route.page === 'upkeep'" />
          <SortPage v-else-if="route.page === 'sort'" />
          <SettingsPage v-else-if="route.page === 'settings'" />
          <ListPage v-else />
        </template>
        <EmptyState v-else art="server" :title="app.problem || 'Opening your base…'" />
      </div>
    </main>
    <template v-if="app.ready">
      <RecordPanel />
      <AddDialog v-if="ui.dialog === 'add'" />
      <ScanDialog v-if="ui.dialog === 'scan'" />
      <ReviewDialog v-if="ui.dialog === 'review' && app.review" :key="app.review.id" />
      <ComputerDialog v-if="ui.dialog === 'computer'" />
      <PhoneDialog v-if="ui.dialog === 'phone'" />
      <DailyDialog v-if="ui.dialog === 'daily'" />
      <SshDialog v-if="ui.dialog === 'ssh'" />
      <TrackDialog v-if="ui.dialog === 'track'" />
      <WatchDialog v-if="ui.dialog === 'watch'" />
      <PlaceDialog v-if="ui.dialog === 'place'" />
      <ConfirmDialog />
    </template>
  </div>
  <Toaster position="top-center" close-button />
</template>
