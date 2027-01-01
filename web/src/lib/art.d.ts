export function drawing(
  name: string,
  neon: boolean,
  count?: number,
  level?: number,
): { w: number; h: number; html: string }
export function fromSet(set: string, name: string): { w: number; h: number; html: string } | null
export function city(): string
