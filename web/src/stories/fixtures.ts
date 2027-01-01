// Made-up items for Storybook. Nothing here comes from a real computer.
import type { Items } from '@/lib/model'
import { addMonths, clean, today } from '@/lib/model'

export const fixtures = (): Items => ({
  pc: clean('asset', {
    name: 'Example PC',
    kind: 'desktop',
    where: 'Desk',
    host: 'example',
    scanned: today(),
    hw: {
      board: { maker: 'ASUS', model: 'EXAMPLE D4', bios: '1601' },
      cpu: { name: 'Intel(R) Core(TM) i5-12400', cores: 6, threads: 12, socket: 'LGA1700' },
      ram: {
        slots: 4,
        max: 128,
        sticks: [
          { gb: 16, type: 'DDR4', mhz: 3200, maker: 'Kingston', part: 'EXAMPLE' },
          { gb: 16, type: 'DDR4', mhz: 3200, maker: 'Kingston', part: 'EXAMPLE' },
        ],
      },
      gpus: [{ name: 'AMD Radeon EXAMPLE', gb: 8 }],
      disks: [{ name: 'Example SSD', gb: 1000, type: 'SATA SSD' }],
      vols: [
        { name: 'C:', gb: 1000, free: 61 },
        { name: 'D: Data', gb: 2000, free: 1100 },
      ],
    },
  }),
  srv: clean('asset', {
    name: 'Example server',
    kind: 'server',
    where: 'Closet',
    spec: { cpu: '4 cores', ram: '16 GB' },
  }),
  dom: clean('asset', {
    name: 'example.com',
    kind: 'domain',
    term: 'auto',
    expires: addMonths(today(), 1),
    every: 12,
    where: 'Example registrar',
  }),
  lic: clean('asset', { name: 'Example Office', kind: 'license', term: 'perpetual', asset: 'pc' }),
  rent: clean('asset', {
    name: 'Example hosting',
    kind: 'domain',
    term: 'manual',
    expires: today(),
    every: 12,
    where: 'Example host',
  }),
  phone: clean('asset', {
    name: 'My phone',
    kind: 'phone',
    spec: { model: 'Example 12', os: 'Android 16', ram: '12 GB' },
  }),
  late: clean('upkeep', {
    name: 'Clean the dust filters',
    kind: 'maintenance',
    asset: 'pc',
    due: addMonths(today(), -1),
    every: 3,
  }),
  soon: clean('upkeep', { name: 'Update the server', kind: 'maintenance', asset: 'srv', due: today(), every: 1 }),
  ask: clean('upkeep', { name: 'Test the backup', kind: 'maintenance', asset: 'srv' }),
  main: clean('quest', {
    name: 'Move every service to the new server',
    line: 'main',
    steps: [
      { n: 'List what runs now', d: true },
      { n: 'Copy the data', d: false },
      { n: 'Switch the address', d: false },
    ],
    note: 'Do it on a weekend.',
  }),
  side: clean('quest', { name: 'Label the cables', line: 'side' }),
  cloud: clean('service', {
    name: 'Nextcloud',
    kind: 'website',
    asset: 'srv',
    state: 'running',
    url: 'https://cloud.example.com',
  }),
  cron: clean('service', {
    name: 'backup.sh',
    kind: 'cron',
    asset: 'srv',
    state: 'stopped',
    schedule: 'Every night at 2',
  }),
  key: clean('key', {
    name: 'example key',
    asset: 'pc',
    pub: 'ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMPLEEXAMP me@example',
  }),
})
