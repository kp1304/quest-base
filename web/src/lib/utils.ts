import type { ClassValue } from 'clsx'
import { clsx } from 'clsx'
import { twMerge } from 'tailwind-merge'

export function cn(...inputs: ClassValue[]) {
  return twMerge(clsx(inputs))
}

/** Pressing a message on top of an open panel or dialog must not close that panel. */
export const keepForMessages = (e: Event) => {
  const t = (e as CustomEvent<{ originalEvent?: Event }>).detail?.originalEvent?.target ?? e.target
  if (t instanceof Element && t.closest('[data-sonner-toaster]')) e.preventDefault()
}
