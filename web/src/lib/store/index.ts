// All data, and every way to change it. The page works in three places: on the homelab server
// (api.php), as a claude.ai artifact, and as a plain file that keeps its data in the browser.
//
// Pages import from '@/lib/store'. In here, a file only uses the ones above it in this list:
export * from './app' // what the page knows now
export * from './items' // reading: gear, quests, upkeep, ...
export * from './say' // messages
export { change } from './save' // writing, and undo
export * from './changes' // what you can do with an item
export { chooseModel } from './models'
export { openReview, saveReview } from './review' // what the AI proposes
export { sync, waitForComputer } from './sync' // how the computers and jobs are doing
export { cancelJob, tellAi } from './ask' // telling the AI something
export { connectPhone, disconnectPhone, phoneOf, rescan, scanPhone } from './devices'
export { signOut, start } from './start'
import './update' // reloads when the server has a newer version
