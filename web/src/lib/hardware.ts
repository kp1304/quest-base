// Turns the raw names a scan reports into something people say.
const FAKE =
  /^(system (product name|manufacturer|version)|to be filled.*|default string|o\.?e\.?m\.?|not specified|unknown|none|n\/?a|0+)?$/i
export const real = (x?: string) => (FAKE.test(x || '') ? '' : x!)
export const size = (g: number) =>
  g >= 950 ? (g / 1000).toFixed(g % 1000 < 50 || g % 1000 > 950 ? 0 : 1) + ' TB' : Math.round(g) + ' GB'
export const cpuName = (n: string) =>
  n
    .replace(/\((R|TM)\)/gi, '')
    .replace(/^\d+th Gen /, '')
    .replace(/ (CPU|Processor)\b/g, '')
    .replace(/ @.*| with Radeon.*/, '')
    .replace(/\s+/g, ' ')
    .trim()
export const gpuName = (n: string) => {
  const b = [...n.matchAll(/\[([^\]]+)\]/g)]
    .map(x => x[1])
    .filter(x => !/^AMD\/ATI$/.test(x))
    .pop()
  return (b || n)
    .replace(/\((R|TM)\)/gi, '')
    .replace(/ Corporation/, '')
    .trim()
}
export const builtIn = (n: string) =>
  /UHD|Iris|HD Graphics|Radeon(\(TM\))? Graphics|Vega \d+ Graphics|Apple|ASPEED|Matrox/i.test(n) && !/Arc/i.test(n)
const MAKERS: Record<string, string> = {
  samsung: 'Samsung',
  hynix: 'SK hynix',
  kingston: 'Kingston',
  corsair: 'Corsair',
  crucial: 'Crucial',
  micron: 'Micron',
  'g skill': 'G.Skill',
}
const maker = (m: string) =>
  MAKERS[Object.keys(MAKERS).find(k => m.toLowerCase().replace(/[.\-]/g, ' ').includes(k)) || ''] ||
  (/^(0x)?[0-9a-f]{4,}$/i.test(m) ? '' : real(m))

export const ramSum = (r: any) => {
  const g: Record<string, number> = {}
  r.sticks.forEach((s: any) => (g[s.gb] = (g[s.gb] || 0) + 1))
  const total = r.sticks.reduce((a: number, s: any) => a + s.gb, 0)
  const type = [...new Set(r.sticks.map((s: any) => s.type).filter((x: string) => x && !/unknown/i.test(x)))].join(
    ' + ',
  )
  const mhz = Math.min(...r.sticks.map((s: any) => s.mhz || 1e9))
  return {
    total,
    mix: Object.entries(g)
      .sort((a, b) => +b[0] - +a[0])
      .map(([s, n]) => `${n} × ${s} GB`)
      .join(' + '),
    kind: type + (type && mhz < 1e9 ? '-' + mhz : ''),
    slots: Math.min(16, Math.max(r.slots, r.sticks.length)),
  }
}

const boardName = (b: any) =>
  [
    real(b.maker)
      .replace(/ (COMPUTER INC\.?|Computer Inc\.?)$/, '')
      .replace(/^ASUSTeK$/i, 'ASUS')
      .replace(/^Micro-Star.*/, 'MSI')
      .replace(/^Gigabyte.*/i, 'Gigabyte'),
    real(b.model),
  ]
    .filter(Boolean)
    .join(' ')
/** The model somebody can look up, or nothing for a home-built desktop. */
export const modelName = (v: any) =>
  real(
    v.hw?.board.maker &&
      (v.spec?.model || '').replace(
        /^(ASUS(TeK.*?)?|Micro-Star.*?|Gigabyte.*?|ASRock.*?) (?=System Product|To Be|Default)/i,
        '',
      ),
  ) ||
  (!v.hw && v.spec?.model) ||
  ''

export interface Part {
  art: string
  count?: number
  level?: number
  label: string
  name: string
  lines: string[]
  slots?: { all: number; used: number }
}
export const partsOf = (v: any): Part[] => {
  const h = v.hw
  const lap = v.kind === 'laptop'
  const out: Part[] = []
  const add = (p: Omit<Part, 'lines'> & { lines: any[] }) => out.push({ ...p, lines: p.lines.filter(Boolean) })
  const bd = boardName(h.board)
  if (bd) add({ art: 'mobo', label: 'Motherboard', name: bd, lines: [real(h.board.bios) && 'BIOS ' + h.board.bios] })
  add({
    art: 'cpu',
    label: 'Processor',
    name: cpuName(h.cpu.name) || 'Unknown',
    lines: [
      [h.cpu.cores && h.cpu.cores + ' cores', h.cpu.threads && h.cpu.threads + ' threads'].filter(Boolean).join(', '),
      real(h.cpu.socket) &&
        !/^(U3E1|CPU ?\d?|SOCKET ?\d?)$/i.test(h.cpu.socket) &&
        'Socket ' + h.cpu.socket.replace(/^socket ?/i, ''),
    ],
  })
  if (h.ram.sticks.length) {
    const r = ramSum(h.ram)
    const free = h.ram.slots - h.ram.sticks.length
    add({
      art: 'ram',
      count: Math.min(8, h.ram.sticks.length),
      label: 'Memory',
      name: `${r.total} GB ${r.kind}`.trim(),
      slots: { all: r.slots, used: h.ram.sticks.length },
      lines: [
        r.mix,
        free > 0 &&
          `${free} slot${free > 1 ? 's' : ''} free${h.ram.max > r.total ? `, up to ${h.ram.max} GB possible` : ''}`,
        ...new Set(h.ram.sticks.map((x: any) => [maker(x.maker), real(x.part)].filter(Boolean).join(' '))),
      ],
    })
  } else {
    add({
      art: 'ram',
      label: 'Memory',
      name: v.spec?.ram || 'Unknown',
      lines: [
        'Separate sticks are not reported' + (v.kind === 'server' ? ', which is normal for a virtual server.' : '.'),
      ],
    })
  }
  for (const g of h.gpus.filter((x: any) => !x.virtual).sort((a: any, b: any) => +builtIn(a.name) - +builtIn(b.name)))
    add(
      builtIn(g.name)
        ? { art: 'igpu', label: 'Built-in graphics', name: gpuName(g.name), lines: ['Part of the processor or board'] }
        : {
            art: lap ? 'lgpu' : 'gpu',
            label: lap ? 'Graphics chip' : 'Graphics card',
            name: gpuName(g.name),
            lines: [g.gb >= 1 && g.gb + ' GB of its own memory'],
          },
    )
  for (const s of h.screens || [])
    add({
      art: s.own ? 'laptop' : 'screen',
      label: s.own ? 'Built-in screen' : 'Monitor',
      name: s.inch >= 5 ? s.inch + ' inch' : `${s.w} × ${s.h}`,
      lines: [s.inch >= 5 && `${s.w} × ${s.h}`, !s.own && s.name],
    })
  if (h.battery)
    add({
      art: 'battery',
      level: h.battery.health,
      label: 'Battery',
      name: h.battery.health + '% of its original capacity',
      lines: [h.battery.cycles && h.battery.cycles + ' charge cycles'],
    })
  for (const d of h.disks)
    add({
      art: /Hard/.test(d.type)
        ? 'hdd'
        : /NVMe/.test(d.type)
          ? 'nvme'
          : /USB/.test(d.type)
            ? 'usb'
            : /Virtual/.test(d.type)
              ? 'storage'
              : 'ssd',
      label: d.type,
      name: size(d.gb),
      lines: [d.name],
    })
  return out
}
/** Three short lines for a gear card. */
export const summary = (v: any): string[] => {
  const h = v.hw
  if (!h) return ['model', 'cpu', 'ram', 'disk'].map(k => v.spec?.[k]).filter(Boolean)
  const r = h.ram.sticks.length ? ramSum(h.ram) : null
  const g = h.gpus.filter((x: any) => !x.virtual)
  const m = g.find((x: any) => !builtIn(x.name)) || g[0]
  return [
    cpuName(h.cpu.name),
    r ? `${r.total} GB ${r.kind}`.trim() : v.spec?.ram,
    m && gpuName(m.name),
    h.disks.length &&
      `${size(h.disks.reduce((a: number, d: any) => a + d.gb, 0))} in ${h.disks.length} drive${h.disks.length > 1 ? 's' : ''}`,
  ].filter(Boolean)
}
