// What the server sends for My day.
export interface Point {
  device: string
  at: number
  lat: number
  lon: number
  acc: number | null
  batt: number | null
}
export interface Tracker {
  id: string
  name: string
  asset: string
  paused: number
  seen: number
  linked: number
  points: number
}
export interface AppTime {
  host: string
  app: string
  title: string
  seconds: number
  site?: string | null
  about?: string | null
  grp?: string | null
  channel?: string
}
/** Anything with a window name on it. `site`, `about` and `grp` come from your own AI, when it has looked. */
export type Window = Pick<AppTime, 'app' | 'title' | 'seconds' | 'site' | 'grp'>
export interface Sorter {
  host: string
  model: string
  done: number
  waiting: number
}
export interface Slot extends AppTime {
  slot: number
}
export interface Day {
  points: Point[]
  trackers: Tracker[]
  apps: AppTime[]
  videos: number
  sorter: Sorter
  days: (Window & { day: string })[]
  slots: Slot[]
  hosts: { host: string; seen: number }[]
}
