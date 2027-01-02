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
import CalendarDialog from '@/components/dialogs/CalendarDialog.vue'
import ComputerDialog from '@/components/dialogs/ComputerDialog.vue'
import DailyDialog from '@/components/dialogs/DailyDialog.vue'
import TermuxDialog from '@/components/dialogs/TermuxDialog.vue'
import PhoneDialog from '@/components/dialogs/PhoneDialog.vue'
import RenewDialog from '@/components/dialogs/RenewDialog.vue'
import ReviewDialog from '@/components/dialogs/ReviewDialog.vue'
import ScanDialog from '@/components/dialogs/ScanDialog.vue'
import SshDialog from '@/components/dialogs/SshDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import JobList from '@/components/JobList.vue'
import RecordPanel from '@/components/RecordPanel.vue'
import { Toaster } from '@/components/ui/sonner'
import { area, moveTo, route } from '@/lib/route'
import { app, sideOf, start } from '@/lib/store'
import { ui } from '@/lib/ui'
import BasePage from '@/pages/BasePage.vue'
import ChatPage from '@/pages/ChatPage.vue'
import ContactsPage from '@/pages/ContactsPage.vue'
import DayPage from '@/pages/DayPage.vue'
import DrivesPage from '@/pages/DrivesPage.vue'
import FilesPage from '@/pages/FilesPage.vue'
import ServersPage from '@/pages/ServersPage.vue'
import NewsPage from '@/pages/NewsPage.vue'
import VideosPage from '@/pages/VideosPage.vue'
import ListPage from '@/pages/ListPage.vue'
import SettingsPage from '@/pages/SettingsPage.vue'
import SortPage from '@/pages/SortPage.vue'
import SignInPage from '@/pages/SignInPage.vue'
import UpkeepPage from '@/pages/UpkeepPage.vue'

onMounted(start)
// Opening something from the dashboard, or from a link, takes you to its side.
watch([() => route.id, () => app.ready], () => {
  const s = sideOf(app.items[route.id])
  if (['personal', 'work'].includes(s) && s !== area.value) moveTo(s)
})
</script>

<template>
  <ArtDefs />
  <SignInPage v-if="app.signedOut" :passkeys="app.hasPasskeys" />
  <div v-else class="flex min-h-dvh">
    <AppNav />
    <main class="min-w-0 flex-1 p-4 pb-28 md:p-6 2xl:p-8">
      <div>
        <JobList />
        <AreaSwitch v-if="app.ready && !['settings', 'sort'].includes(route.page)" class="mb-4 md:hidden" />
        <template v-if="app.ready">
          <BasePage v-if="route.page === 'base'" />
          <DayPage :key="area" v-else-if="route.page === 'day'" />
          <NewsPage :key="area" v-else-if="route.page === 'news'" />
          <ChatPage :key="area" v-else-if="route.page === 'chat'" />
          <VideosPage v-else-if="route.page === 'videos'" />
          <ContactsPage :key="area" v-else-if="route.page === 'contacts'" />
          <DrivesPage :key="area" v-else-if="route.page === 'drives'" />
          <FilesPage :key="area" v-else-if="route.page === 'files'" />
          <ServersPage v-else-if="route.page === 'servers'" />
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
      <CalendarDialog v-if="ui.dialog === 'calendar'" />
      <ComputerDialog v-if="ui.dialog === 'computer'" />
      <PhoneDialog v-if="ui.dialog === 'phone'" />
      <DailyDialog v-if="ui.dialog === 'daily'" />
      <TermuxDialog v-if="ui.dialog === 'termux'" />
      <SshDialog v-if="ui.dialog === 'ssh'" />
      <RenewDialog v-if="ui.dialog === 'renew'" />
      <TrackDialog v-if="ui.dialog === 'track'" />
      <WatchDialog v-if="ui.dialog === 'watch'" />
      <PlaceDialog v-if="ui.dialog === 'place'" />
      <ConfirmDialog />
    </template>
  </div>
  <Toaster position="top-center" close-button />
</template>
