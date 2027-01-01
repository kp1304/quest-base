// Small choices that this browser remembers, such as the theme. A browser can block storage (private
// windows, strict settings). Then reading gives nothing and writing does nothing, and the page still works.
export const kept = (key: string): string => {
  try {
    return localStorage.getItem(key) || ''
  } catch {
    return ''
  }
}
/** Gives back whether it worked. */
export const keep = (key: string, value: string): boolean => {
  try {
    localStorage.setItem(key, value)
    return true
  } catch {
    return false
  }
}
