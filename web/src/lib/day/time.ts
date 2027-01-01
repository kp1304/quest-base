// Days, months and hours. Days are YYYY-MM-DD and months YYYY-MM, where you are.
import { dateText } from '../model'

/** The start and end of a day where you are, in Unix seconds. */
export const bounds = (day: string) => {
  const [y, m, d] = day.split('-').map(Number)
  return { from: +new Date(y, m - 1, d) / 1000, to: +new Date(y, m - 1, d + 1) / 1000 }
}
/** The day n days later. */
export const move = (day: string, n: number) => {
  const [y, m, d] = day.split('-').map(Number)
  return dateText(new Date(y, m - 1, d + n))
}
/** Every day of a month such as 2026-12. */
export const daysIn = (month: string) => {
  const [y, m] = month.split('-').map(Number)
  return Array.from({ length: new Date(y, m, 0).getDate() }, (_, i) => `${month}-${String(i + 1).padStart(2, '0')}`)
}
export const moveMonth = (month: string, n: number) => {
  const [y, m] = month.split('-').map(Number)
  return dateText(new Date(y, m - 1 + n, 1)).slice(0, 7)
}
export const hm = (unix: number) => new Date(unix * 1000).toTimeString().slice(0, 5)
export const span = (s: number) => {
  const m = Math.round(s / 60)
  const h = Math.floor(m / 60)
  return h ? (m % 60 ? `${h} h ${m % 60} min` : `${h} h`) : `${Math.max(1, m)} min`
}
