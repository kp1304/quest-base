// Dates are plain YYYY-MM-DD text, like a DATE column: they sort and compare as text, and they never move
// a day because of a time zone.
const two = (n: number) => String(n).padStart(2, '0')
/** The date of a moment, where you are. */
export const dateText = (d: Date) => `${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())}`
export const today = () => dateText(new Date())
export const isDate = (s: any) => /^\d{4}-\d\d-\d\d$/.test(s || '') && !Number.isNaN(Date.parse(s))
/** How many days from now. Negative is in the past. */
export const days = (d: string) => Math.round((Date.parse(d) - Date.parse(today())) / 864e5)
/** The 31st plus one month is the last day of the next month. */
export const addMonths = (d: string, m: number) => {
  const [y, mo, da] = d.split('-').map(Number)
  const last = new Date(Date.UTC(y, mo - 1 + m + 1, 0)).getUTCDate()
  return new Date(Date.UTC(y, mo - 1 + m, Math.min(da, last))).toISOString().slice(0, 10)
}
/** Reads 2027-03-14, 2027/3/14 or 20270314. Anything else gives an empty text. */
export const readDate = (s: any) => {
  const m = /^\s*(\d{4})[-/. ]?(\d{1,2})[-/. ]?(\d{1,2})\s*$/.exec(s || '')
  const d = m ? `${m[1]}-${m[2].padStart(2, '0')}-${m[3].padStart(2, '0')}` : ''
  return isDate(d) && new Date(d).toISOString().startsWith(d) ? d : ''
}
/** From Unix seconds, which is what the server sends. */
export const dayOf = (unix: number) => dateText(new Date(unix * 1000))
export const clock = (unix: number) => dayOf(unix) + ' ' + new Date(unix * 1000).toTimeString().slice(0, 5)
export const when = (d: string) => {
  if (!d) return 'Set a date'
  const n = days(d)
  return n < 0
    ? `${-n} day${n === -1 ? '' : 's'} late`
    : n === 0
      ? 'Today'
      : n === 1
        ? 'Tomorrow'
        : n < 60
          ? `In ${n} days`
          : d
}
export const repeats = (every: number) =>
  !every ? '' : ({ 1: 'monthly', 12: 'yearly' } as any)[every] || `every ${every} months`
