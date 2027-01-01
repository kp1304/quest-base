// Gives the dots of a map their places. Lines pull like springs and dots push each other away, until it is
// calm (d3-force does the sums). A dot you moved yourself stays where you put it.
import type { Simulation, SimulationNodeDatum } from 'd3-force'
import { forceCollide, forceLink, forceManyBody, forceRadial, forceSimulation, forceX, forceY } from 'd3-force'

export interface Spot extends SimulationNodeDatum {
  id: string
  away: boolean
  x: number
  y: number
}
export type Spots = Map<string, Spot>
type Kept = Record<string, [number, number]>

interface Ends {
  from: string
  to: string
}

/** How much is in each other's way: lines that cross count once, and a dot on top of a line three times. */
const tangles = (spots: Spots, lines: Ends[]) => {
  const ends = lines.map(l => [spots.get(l.from)!, spots.get(l.to)!])
  const side = (a: Spot, b: Spot, c: Spot) => (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
  let n = 0
  ends.forEach(([a, b], i) => {
    for (const [c, d] of ends.slice(i + 1))
      if (new Set([a, b, c, d]).size === 4 && side(a, b, c) * side(a, b, d) < 0 && side(c, d, a) * side(c, d, b) < 0)
        n++
    const long = Math.hypot(b.x - a.x, b.y - a.y) || 1
    for (const s of spots.values()) {
      if (s === a || s === b) continue
      const along = ((s.x - a.x) * (b.x - a.x) + (s.y - a.y) * (b.y - a.y)) / long
      if (along > 0 && along < long && Math.abs(side(a, b, s)) / long < 34) n += 3
    }
  })
  return n
}

/** One attempt, already calm. Another `turn` starts from other places, so it ends differently. */
const attempt = (dots: { id: string; away: boolean }[], lines: Ends[], kept: Kept, wide: number, turn: number) => {
  const ring = 130 + dots.length * 9
  const spots: Spots = new Map(
    dots.map((d, i) => {
      // A spiral to start from. What is outside your home starts further out.
      const far = (d.away ? ring : 30) + i * 6
      const angle = i * (2.4 + turn * 0.37) + turn
      const [x, y] = kept[d.id] || [Math.cos(angle) * far, Math.sin(angle) * far]
      return [d.id, { id: d.id, away: d.away, x, y, ...(kept[d.id] && { fx: x, fy: y }) }]
    }),
  )
  const sim = forceSimulation([...spots.values()])
    .force(
      'lines',
      forceLink<Spot, any>(lines.map(l => ({ source: l.from, target: l.to })))
        .id(s => s.id)
        .distance(130)
        .strength(0.35),
    )
    .force('push', forceManyBody().strength(-620).distanceMax(700))
    .force('room', forceCollide(46))
    // A wide box pulls more from top to bottom, and a phone held upright more from the sides.
    .force('x', forceX(0).strength(0.06 / wide))
    .force('y', forceY(0).strength(0.06 * wide))
    .force(
      'outside',
      forceRadial<Spot>(ring).strength(s => (s.away ? 0.2 : 0)),
    )
    .stop()
  sim.tick(300)
  return { spots, sim }
}

/** Makes a few attempts and takes the one with the fewest lines across each other. `wide` is the width of the box by its height. */
export const startUntangling = (
  dots: { id: string; away: boolean }[],
  lines: Ends[],
  kept: Kept,
  wide: number,
  moved: () => void,
): { spots: Spots; sim: Simulation<Spot, undefined> } => {
  const shape = Math.max(0.6, Math.min(1.6, wide))
  let best = attempt(dots, lines, kept, shape, 0)
  let least = tangles(best.spots, lines)
  const until = performance.now() + 150 // a large map gets fewer attempts, so the page does not wait
  for (let turn = 1; turn < 24 && least && performance.now() < until; turn++) {
    const next = attempt(dots, lines, kept, shape, turn)
    const n = tangles(next.spots, lines)
    if (n < least) [best, least] = [next, n]
  }
  best.sim.on('tick', moved)
  return best
}
