// Every picture in the app. Light themes: small pixel drawings. Dark themes: line drawings,
// 120 by 90, coloured by the classes in theme.css. Use them through <Art>, never directly.
import { ICON_SETS } from './icon-sets'
const PAL = {
  k: '#10282b',
  g: '#8fa3a6',
  w: '#fff',
  b: '#2f9fb0',
  m: '#3fc79f',
  c: '#ff7a59',
  y: '#ffc93c',
  d: '#4b6265',
  p: '#9b4f96',
  r: '#e8391a',
  n: '#1f7a6d',
  s: '#c9d2d3',
  x: '#1b1f27',
  l: '#eef2f2',
}
const ART = {
  desktop: [
    '..kkkkkkkk..',
    '..kddddddk..',
    '..kdggggdk..',
    '..kddddddk..',
    '..kdmdddck..',
    '..kdkkkkdk..',
    '..kdkbbkdk..',
    '..kdkbbkdk..',
    '..kddddddk..',
    '..kkkkkkkk..',
  ],
  laptop: [
    '............',
    '.kkkkkkkkkk.',
    '.kbbbbbbbbk.',
    '.kbwbbbbbbk.',
    '.kbbwbbbbbk.',
    '.kbwbmmbbbk.',
    '.kbbbbbbbbk.',
    '.kkkkkkkkkk.',
    'kggggggggggk',
    'kkkkkkkkkkkk',
  ],
  server: [
    '.kkkkkkkkkk.',
    '.kddddddddk.',
    '.kdmdggggdk.',
    '.kkkkkkkkkk.',
    '.kddddddddk.',
    '.kdmdggggdk.',
    '.kkkkkkkkkk.',
    '.kddddddddk.',
    '.kdcdggggdk.',
    '.kkkkkkkkkk.',
  ],
  storage: [
    '............',
    '.kkkkkkkkkk.',
    '.kddddddddk.',
    '.kdkkdkkdmk.',
    '.kdkgdkgdkk.',
    '.kdkgdkgdmk.',
    '.kdkgdkgdkk.',
    '.kdkkdkkdbk.',
    '.kddddddddk.',
    '.kkkkkkkkkk.',
  ],
  network: [
    '.k........k.',
    '.k..bbbb..k.',
    '.k.b....b.k.',
    '.k...bb...k.',
    '.k........k.',
    'kkkkkkkkkkkk',
    'kwwwwwwwwwwk',
    'kwmwmwcwwggk',
    'kwwwwwwwwwwk',
    'kkkkkkkkkkkk',
  ],
  domain: [
    '...kkkkkk...',
    '..kbbmmbbk..',
    '.kbbmmmmbbk.',
    '.kbmmmmbbbk.',
    '.kbbmmbbbbk.',
    '.kbbbbbmmbk.',
    '.kbbbbmmmbk.',
    '.kbbbbbmmbk.',
    '..kbbbbbbk..',
    '...kkkkkk...',
  ],
  license: [
    '............',
    '..kkkk......',
    '.kyyyyk.....',
    'kyykkyykkkkk',
    'kyk..kyyyyyk',
    'kyk..kyykykk',
    'kyykkyyk.k.k',
    '.kyyyyk.....',
    '..kkkk......',
    '............',
  ],
  phone: [
    '...kkkkkk...',
    '...kggggk...',
    '...kbbbbk...',
    '...kbwbbk...',
    '...kbbwbk...',
    '...kbbbbk...',
    '...kbmmbk...',
    '...kbbbbk...',
    '...kgkkgk...',
    '...kkkkkk...',
  ],
  screen: [
    'kkkkkkkkkkkk',
    'kbbbbbbbbbbk',
    'kbwwbbbbbbbk',
    'kbbbbbbmmbbk',
    'kbbbbbmmmmbk',
    'kmmmmmmmmmmk',
    'kkkkkkkkkkkk',
    '....kggk....',
    '...kggggk...',
    '...kkkkkk...',
  ],
  other: [
    '............',
    '.kkkkkkkkkk.',
    '.kyyycyyyyk.',
    '.kyyycyyyyk.',
    '.kkkkkkkkkk.',
    '.kyyycyyyyk.',
    '.kyyycyyyyk.',
    '.kyyycyyyyk.',
    '.kyyycyyyyk.',
    '.kkkkkkkkkk.',
  ],
  website: [
    '...kkkk.....',
    '..kwwwwkkk..',
    '.kwwwwwwwwk.',
    'kwwwwwwwwwwk',
    'kwwwwwwwwwwk',
    '.kkkkkkkkkk.',
    '.....k......',
    '..kkkkkkkk..',
    '..kbbbbbbk..',
    '..kkkkkkkk..',
  ],
  container: [
    '............',
    '....kkkk....',
    '....kbbk....',
    '.kkkkkkkkkk.',
    '.kbbkbbkbbk.',
    '.kkkkkkkkkk.',
    'kddddddddddk',
    'kdwdddddddk.',
    '.kddddddkk..',
    '..kkkkkk....',
  ],
  cron: [
    '...kkkkkk...',
    '..kwwwwwwk..',
    '.kwwwkwwwwk.',
    '.kwwwkwwwwk.',
    '.kwwwkwwwwk.',
    '.kwwwkcccwk.',
    '.kwwwwwwwwk.',
    '.kwwwwwwwwk.',
    '..kwwwwwwk..',
    '...kkkkkk...',
  ],
  game: [
    '............',
    '..kkk..kkk..',
    '.kdddkkdddk.',
    'kddwddddddck',
    'kdwwwddddcdk',
    'kddwddddddyk',
    'kddddkkddddk',
    'kdddk..kdddk',
    '.kkk....kkk.',
    '............',
  ],
  system: [
    '.....kk.....',
    '.kk.kggk.kk.',
    '.kgkggggkgk.',
    '..kggkkggk..',
    'kkggkyykggkk',
    'kkggkyykggkk',
    '..kggkkggk..',
    '.kgkggggkgk.',
    '.kk.kggk.kk.',
    '.....kk.....',
  ],
  quest: [
    '.....kcc....',
    '.....kcccc..',
    '.....kcc....',
    '.....kw.....',
    '....kwwk....',
    '...kwwwwk...',
    '..knnwwnnk..',
    '.knnnnynnnk.',
    'knnnnynnnnnk',
    'kkkkkkkkkkkk',
  ],
  tablet: [
    '............',
    'kkkkkkkkkkkk',
    'kbbbbbbbbbbk',
    'kbmbybcbwbbk',
    'kbbbbbbbbbbk',
    'kbbbbbmbbbbk',
    'kbbmbmmmbbbk',
    'kbmmmmmmmbbk',
    'kkkkkkkkkkkk',
    '............',
  ],
  console: [
    '.kkk........',
    '.kdk........',
    '.kbk........',
    '.kbk........',
    '.kbk.kkkkkk.',
    '.kbkkddddddk',
    '.kdkkdwddcdk',
    '.kdkkddddydk',
    '.kmkkdkkkkdk',
    '.kkkkkk..kkk',
  ],
  watch: [
    '....kddk....',
    '....kddk....',
    '...kkkkkk...',
    '..kbbbbbbk..',
    '..kbbwbbbkk.',
    '..kbbwwbbkk.',
    '..kbbbbbbk..',
    '...kkkkkk...',
    '....kddk....',
    '....kddk....',
  ],
  printer: [
    '...kkkkkk...',
    '...kwwwwk...',
    '...kwwwwk...',
    '.kkkkkkkkkk.',
    '.kggggggmgk.',
    '.kggggggggk.',
    '.kgkkkkkkgk.',
    '.kkwwwwwwkk.',
    '...kwbbwk...',
    '...kkkkkk...',
  ],
  television: [
    '...k....k...',
    '....k..k....',
    'kkkkkkkkkkkk',
    'kbbbbbbbbbbk',
    'kbbbwbbbbbbk',
    'kbbbwwbbbbbk',
    'kbbbwbbbbbbk',
    'kbbbbbbbbbbk',
    'kkkkkkkkkkkk',
    '..kk....kk..',
  ],
  card: [
    '..kkkkkkk...',
    '..kyyyyykk..',
    '..kyyyyydk..',
    '..kddddddk..',
    '..kbbbbbbk..',
    '..kbwwwwbk..',
    '..kbbbbbbk..',
    '..kbwwbbbk..',
    '..kddddddk..',
    '..kkkkkkkk..',
  ],
}
const box = a => {
  const e = 'k'.repeat(a[0].length + 2)
  return [e, ...a.map(l => 'k' + l + 'k'), e]
}
Object.assign(ART, {
  mobo: box([
    'nnnnnnnnnnnnnnnn',
    'nggnnnnnnnnxnxnn',
    'nggnssssnnnxnxnn',
    'nggnskksnnnxnxnn',
    'nggnskksnnnxnxnn',
    'nggnssssnnnxnxnn',
    'nnnnnnnnnnnxnxnn',
    'nnnnnnnnnnnnnnnn',
    'nxxxxxxxxxxnnccn',
    'nnnnnnnnnnnnnccn',
    'nyynnddddnnnnnnn',
    'nnnnnnnnnnnnnnnn',
    'nxxxxxxxxxxnnmmn',
    'nnnnnnnnnnnnnnnn',
  ]),
  cpu: box([
    'nynynnynynyn',
    'yssssssssssn',
    'nsllllllllsn',
    'ysllllllllsy',
    'nslddddddlsn',
    'ysllllllllsy',
    'nslddddlllsn',
    'ysllllllllsy',
    'nsllllllllsn',
    'nssssssssssy',
    'nynynynnynyn',
  ]),
  ram: box([
    'nnnnnnnnnnnnnnnnnnnnnn',
    'nxxxnxxxnnxxxnxxxnnwwn',
    'nxxxnxxxnnxxxnxxxnnwwn',
    'nnnnnnnnnnnnnnnnnnnnnn',
    'yyyyyyyyyynyyyyyyyyyyy',
  ]),
  gpu: box([
    'ssxxxxxxxxxxxxxxxxxxxxxx',
    'ssxxxddddxxxxxxxddddxxxx',
    'ssxxdggggdxxxxxdggggdxxx',
    'ssxdggddggdxxxdggddggdxx',
    'ssxdgdccdgdxxxdgdccdgdxx',
    'ssxdggddggdxxxdggddggdxx',
    'ssxxdggggdxxxxxdggggdxxx',
    'ssxxxddddxxxxxxxddddxxxx',
    'ssxxxxxxxxxxxxxxxxxxxxxx',
    'ssxxyyyyyyyyyyyxxxxxxxxx',
  ]),
  hdd: box([
    'ssssssssssss',
    'sswwwwwwwwss',
    'swwggggggwws',
    'swggggggggws',
    'swgggddgggws',
    'swggdkkdggws',
    'swggdkkdggws',
    'swgggddgggws',
    'swggggggggws',
    'swwggggggdws',
    'sswwwwwwddss',
    'sssssssdddss',
    'ssssssssssss',
  ]),
  ssd: box([
    'xxxxxxxxxxxx',
    'xddddddddddx',
    'xdbbbbbbbbdx',
    'xdbwwwwbbbdx',
    'xdbbbbbbbbdx',
    'xdbwwbbbbbdx',
    'xdbbbbbbbbdx',
    'xddddddddddx',
    'xddddddddddx',
    'xxyyyyyyyxxx',
  ]),
  nvme: box([
    'nnnnnnnnnnnnnnnnnnnn',
    'ynxxxnxxxxnxxxxnnnnn',
    'ynxxxnxxxxnxxxxnnwwn',
    'ynxxxnxxxxnxxxxnnnnn',
    'nnnnnnnnnnnnnnnnnnnn',
  ]),
  lgpu: box([
    'nnnnnnnnnnnnnnnnnn',
    'nxxnnsssssssnnxxnn',
    'nxxnnsxxxxxsnnxxnn',
    'nnnnnsxlllxsnnnnnn',
    'nxxnnsxlxxxsnnxxnn',
    'nxxnnsxxxxxsnnxxnn',
    'nnnnnsssssssnnnnnn',
    'nnxxnnxxnnxxnnyynn',
    'nnnnnnnnnnnnnnnnnn',
  ]),
  igpu: box([
    'ynynynynyn',
    'nssssssssy',
    'ysbbbbbbsn',
    'nsbwwbbbsy',
    'ysbbbbbbsn',
    'nsbbbmmbsy',
    'ysbbmmmmsn',
    'nssssssssy',
    'ynynynynyn',
  ]),
  battery: box([
    'ssssssssssssssss..',
    'smmmmmmmmmmmmmms..',
    'smmmmmmmmmmmmmmsss',
    'smmmmmmmmmmmmmmsss',
    'smmmmmmmmmmmmmmsss',
    'smmmmmmmmmmmmmms..',
    'ssssssssssssssss..',
  ]),
  usb: box(['ssssddddddddddd', 'skksddddddddddd', 'ssssddddccddddd', 'skksddddccddddd', 'ssssddddddddddd']),
})
const nr = (c, x, y, w, h, q = 0) => `<rect class="${c}" x="${x}" y="${y}" width="${w}" height="${h}" rx="${q}"/>`,
  no = (c, x, y, q) => `<circle class="${c}" cx="${x}" cy="${y}" r="${q}"/>`,
  np = (c, d) => `<path class="${c}" d="${d}"/>`
const nn = (n, f) => Array.from({ length: n }, (_, i) => f(i)).join('')
const fan = (x, y, q) =>
  no('d', x, y, q) +
  no('l', x, y, q) +
  nn(
    7,
    i =>
      `<path class="s" transform="rotate(${(i * 360) / 7} ${x} ${y})" d="M${x} ${y - q * 0.24}Q${x + q * 0.62} ${y - q * 0.4} ${x + q * 0.36} ${y - q * 0.84}Q${x - q * 0.05} ${y - q * 0.72} ${x} ${y - q * 0.24}Z"/>`,
  ) +
  no('p', x, y, q * 0.2)
const pins = (x, y, w, h) =>
  nn(8, i => nr('y', x + 3 + (i * (w - 9)) / 7, y - 6, 3, h + 12)) +
  nn(8, i => nr('y', x - 6, y + 3 + (i * (h - 9)) / 7, w + 12, 3))
const NEON = {
  laptop:
    nr('b', 22, 10, 76, 54, 5) +
    nr('g', 28, 16, 64, 42, 2) +
    nr('p', 34, 23, 12, 3, 1) +
    nr('c', 49, 23, 24, 3, 1) +
    nr('c', 40, 31, 30, 3, 1) +
    nr('y', 74, 31, 10, 3, 1) +
    nr('e', 40, 39, 18, 3, 1) +
    nr('c', 34, 47, 14, 3, 1) +
    np('b', 'M16 68H104L116 82Q117 87 112 87H8Q3 87 4 82Z') +
    np('w', 'M24 74H96M21 79H40M80 79H99') +
    nr('p', 49, 78, 22, 3, 1.5),
  desktop:
    nr('b', 30, 4, 60, 82, 6) +
    nr('g', 36, 10, 42, 54, 3) +
    fan(57, 25, 11) +
    fan(57, 49, 11) +
    nr('p', 82, 12, 3, 50, 1.5) +
    nr('c', 36, 70, 30, 3, 1.5) +
    nr('s', 36, 76, 20, 3, 1.5) +
    no('e', 80, 73, 4) +
    nr('s', 36, 86, 10, 3) +
    nr('s', 74, 86, 10, 3),
  server: nn(
    3,
    i =>
      nr('b', 10, 8 + i * 27, 100, 23, 3) +
      nn(6, k => nr('s', 42 + k * 8, 14 + i * 27, 4, 11, 1)) +
      no('e', 20, 19.5 + i * 27, 3) +
      no(i === 2 ? 'p' : 'c', 30, 19.5 + i * 27, 3) +
      nr('c', 94, 14 + i * 27, 8, 3, 1) +
      nr('w', 94, 21 + i * 27, 8, 4, 1),
  ),
  storage:
    nr('b', 18, 10, 84, 76, 7) +
    nn(
      4,
      i =>
        nr('g', 26 + i * 17.5, 20, 14, 46, 2) +
        nr('s', 30 + i * 17.5, 26, 6, 3, 1) +
        no(i === 3 ? 'p' : 'e', 33 + i * 17.5, 58, 2.4),
    ) +
    nr('c', 28, 74, 34, 3, 1.5) +
    no('c', 92, 75.5, 3.4),
  network:
    np('l', 'M26 58L18 14M94 58L102 14') +
    no('p', 18, 13, 4) +
    no('p', 102, 13, 4) +
    np('m', 'M46 40Q60 26 74 40M38 31Q60 10 82 31') +
    no('p', 60, 48, 3.4) +
    nr('b', 8, 58, 104, 28, 8) +
    nn(5, i => no(i === 2 ? 'y' : 'e', 24 + i * 11, 72, 2.8)) +
    nr('c', 84, 70, 18, 4, 2),
  domain:
    no('g', 60, 46, 39) +
    no('l', 60, 46, 39) +
    np('l', 'M60 7Q36 46 60 85M60 7Q84 46 60 85M60 7V85M21 46H99') +
    np('w', 'M28 26Q60 38 92 26M28 66Q60 54 92 66') +
    no('p', 44, 32, 4) +
    no('y', 78, 57, 4) +
    np('m', 'M44 32Q66 30 78 57'),
  license:
    no('q', 34, 46, 24) +
    no('d', 34, 46, 10) +
    no('m', 34, 46, 10) +
    np('q', 'M57 40H112V62H103V52H95V60H86V52H57Z') +
    nr('y', 62, 44, 40, 3, 1.5) +
    no('p', 34, 46, 3),
  phone:
    nr('b', 38, 3, 44, 84, 9) +
    nr('g', 43, 11, 34, 64, 3) +
    nr('p', 48, 18, 14, 3, 1) +
    nr('c', 48, 25, 24, 3, 1) +
    nr('c', 48, 32, 18, 3, 1) +
    nn(4, i => nr(i % 2 ? 'p' : 'c', 48 + i * 7, 66 - [14, 22, 10, 18][i], 4, [14, 22, 10, 18][i], 1)) +
    nr('s', 53, 80, 14, 2.6, 1.3),
  screen:
    nr('b', 6, 6, 108, 62, 5) +
    nr('g', 12, 12, 96, 50, 2) +
    np('p', 'M12 62V48H22V38H31V50H40V30H50V44H57V52H68V34H76V46H84V26H93V48H100V42H108V62Z') +
    no('y', 34, 24, 6) +
    nn(4, i => nr('c', 60 + i * 10, 18, 6, 2, 1)) +
    nr('s', 53, 68, 14, 12) +
    nr('b', 34, 80, 52, 7, 3),
  other:
    np('b', 'M60 8L104 28V68L60 88L16 68V28Z') +
    np('l', 'M16 28L60 48L104 28M60 48V88') +
    np('m', 'M38 18L82 38V52') +
    nr('y', 26, 58, 14, 3),
  website:
    nr('b', 8, 10, 104, 76, 6) +
    np('w', 'M8 26H112') +
    no('p', 17, 18, 3) +
    no('y', 26, 18, 3) +
    no('e', 35, 18, 3) +
    nr('d', 46, 14, 56, 8, 4) +
    nr('g', 16, 34, 42, 44, 2) +
    np('m', 'M20 72L32 56L40 64L52 46') +
    nr('c', 66, 36, 36, 4, 2) +
    nr('s', 66, 46, 30, 3, 1.5) +
    nr('s', 66, 54, 34, 3, 1.5) +
    nr('p', 66, 66, 20, 9, 3),
  container:
    nn(3, i => {
      const x = [34, 8, 60][i],
        y = [10, 48, 48][i]
      return nr(i ? 'b' : 'q', x, y, 50, 37, 2) + nn(5, k => np('w', `M${x + 9 + k * 8} ${y + 7}V${y + 30}`))
    }) +
    nr('y', 40, 40, 10, 3) +
    nr('e', 14, 79, 10, 2.6) +
    nr('e', 66, 79, 10, 2.6),
  cron:
    no('b', 60, 46, 40) +
    no('d', 60, 46, 31) +
    nn(
      12,
      i =>
        `<rect class="${i % 3 ? 's' : 'c'}" x="58.8" y="18" width="2.6" height="${i % 3 ? 5 : 8}" transform="rotate(${i * 30} 60 46)"/>`,
    ) +
    np('m', 'M60 46V25M60 46L76 55') +
    no('y', 60, 46, 4),
  game:
    np('b', 'M32 24H88Q104 24 109 46L114 72Q115 86 103 86Q95 86 87 70H33Q25 86 17 86Q5 86 6 72L11 46Q16 24 32 24Z') +
    np('c', 'M30 36H37V43H44V50H37V57H30V50H23V43H30Z') +
    no('p', 86, 38, 4.5) +
    no('y', 95, 47, 4.5) +
    no('e', 77, 47, 4.5) +
    no('c', 86, 56, 4.5) +
    nr('s', 53, 40, 6, 3, 1.5) +
    nr('s', 62, 40, 6, 3, 1.5),
  system:
    nn(8, i => `<rect class="b" x="52" y="3" width="16" height="20" rx="2" transform="rotate(${i * 45} 60 46)"/>`) +
    no('b', 60, 46, 29) +
    no('d', 60, 46, 13) +
    no('m', 60, 46, 13) +
    nn(8, i => `<rect class="c" x="58.7" y="22" width="2.6" height="6" transform="rotate(${i * 45 + 22.5} 60 46)"/>`),
  quest:
    np('b', 'M6 86L44 34L58 52L70 24L114 86Z') +
    np('s', 'M70 24L83 42L75 47L69 41L62 46L61 42Z') +
    np('m', 'M70 24V3') +
    np('p', 'M71 3L96 10L71 18Z') +
    np('w', 'M24 82Q44 78 50 70T70 58T74 47') +
    no('e', 24, 82, 3.6) +
    no('e', 50, 70, 3.6) +
    no('y', 70, 58, 3.6),
  mobo:
    nr('b', 18, 3, 84, 84, 4) +
    np('w', 'M46 34V48H30M58 34V52H78M66 22H76') +
    nr('d', 36, 12, 30, 24, 2) +
    nr('l', 36, 12, 30, 24, 2) +
    nr('s', 43, 17, 16, 14, 1) +
    nr('c', 76, 10, 5, 34, 1) +
    nr('p', 85, 10, 5, 34, 1) +
    nr('y', 24, 54, 46, 4, 1) +
    nr('s', 24, 64, 46, 4, 1) +
    nr('c', 24, 74, 46, 4, 1) +
    nr('q', 78, 56, 16, 16, 2) +
    no('e', 28, 14, 2.4) +
    no('e', 28, 22, 2.4) +
    nr('p', 78, 78, 16, 3, 1),
  cpu:
    pins(30, 16, 60, 62) +
    nr('b', 30, 16, 60, 62, 4) +
    nr('g', 39, 25, 42, 44, 3) +
    nr('c', 47, 36, 26, 4, 2) +
    nr('p', 47, 44, 18, 4, 2) +
    nr('s', 47, 52, 22, 3, 1.5) +
    np('y', 'M39 69V62L46 69Z'),
  gpu:
    nr('s', 2, 10, 6, 76, 1) +
    nr('b', 8, 18, 108, 54, 8) +
    np('m', 'M14 26H50L58 34M110 64H74L66 56') +
    fan(36, 46, 20) +
    fan(86, 46, 20) +
    nr('y', 24, 73, 44, 7, 1) +
    nn(8, i => nr('d', 28 + i * 5, 73, 1.6, 7)) +
    nr('p', 54, 64, 12, 3, 1.5),
  lgpu:
    nr('b', 10, 14, 100, 72, 5) +
    np('w', 'M38 32H24M38 50H24M38 68H24M82 32H96M82 50H96M82 68H96') +
    nr('q', 38, 28, 44, 44, 3) +
    nr('g', 47, 37, 26, 26, 2) +
    nr('c', 53, 47, 14, 3, 1.5) +
    nr('p', 53, 53, 9, 3, 1.5) +
    nn(3, i => nr('s', 17, 26 + i * 18, 12, 11, 1) + nr('s', 91, 26 + i * 18, 12, 11, 1)),
  igpu:
    pins(32, 18, 56, 58) +
    nr('b', 32, 18, 56, 58, 4) +
    nr('g', 41, 27, 38, 40, 2) +
    np('p', 'M41 67V56H48V48H55V58H61V44H68V54H74V50H79V67Z') +
    no('y', 52, 37, 4),
  hdd:
    nr('b', 24, 3, 72, 84, 6) +
    no('g', 60, 38, 29) +
    no('l', 60, 38, 29) +
    no('w', 60, 38, 21) +
    no('w', 60, 38, 14) +
    no('p', 60, 38, 6) +
    np('m', 'M85 76L66 45') +
    no('y', 85, 76, 5) +
    nr('s', 32, 76, 30, 4, 2),
  ssd:
    nr('b', 22, 12, 76, 75, 7) +
    nr('g', 30, 20, 60, 40, 3) +
    nr('c', 37, 29, 30, 5, 2) +
    nr('p', 37, 39, 18, 4, 2) +
    nr('s', 37, 48, 40, 3, 1.5) +
    nr('y', 34, 72, 52, 6, 1) +
    nn(9, i => nr('d', 38 + i * 5.4, 72, 1.6, 6)) +
    no('e', 84, 29, 2.6),
  nvme:
    nr('b', 4, 52, 112, 35, 3) +
    nr('y', 4, 57, 7, 25) +
    nr('g', 18, 58, 24, 23, 2) +
    nr('c', 22, 63, 12, 3, 1) +
    nr('p', 22, 69, 8, 3, 1) +
    nr('d', 49, 58, 22, 23, 2) +
    nr('l', 49, 58, 22, 23, 2) +
    nr('d', 77, 58, 22, 23, 2) +
    nr('l', 77, 58, 22, 23, 2) +
    no('d', 113, 69.5, 5) +
    no('e', 105, 61, 2),
  usb:
    nr('s', 6, 54, 28, 24, 2) +
    nr('d', 12, 59, 6, 5) +
    nr('d', 12, 68, 6, 5) +
    nr('b', 32, 46, 82, 40, 8) +
    no('e', 46, 66, 3.4) +
    nr('p', 58, 62, 34, 3, 1.5) +
    nr('c', 58, 69, 22, 3, 1.5),
  tablet:
    nr('b', 12, 12, 96, 74, 8) +
    nr('g', 20, 19, 80, 60, 3) +
    nn(4, i => nr(['c', 'p', 'y', 'e'][i], 28 + i * 17, 27, 11, 11, 3)) +
    np('p', 'M20 79V66L38 54L52 64L72 48L100 68V79Z') +
    no('s', 104, 49, 1.8),
  console:
    nr('b', 14, 8, 34, 78, 6) +
    nr('p', 29, 16, 3, 50, 1.5) +
    no('e', 30.5, 76, 3) +
    np(
      'q',
      'M62 50H100Q108 50 110 60L114 78Q114 87 107 86Q102 85 97 77H65Q60 85 55 86Q48 87 48 78L52 60Q54 50 62 50Z',
    ) +
    np('l', 'M64 58V68M59 63H69') +
    no('y', 96, 59, 2.6) +
    no('e', 101, 64, 2.6) +
    no('c', 91, 64, 2.6),
  watch:
    np('b', 'M44 4H76L80 24H40ZM40 66H80L76 87H44Z') +
    nr('b', 32, 18, 56, 54, 14) +
    nr('g', 38, 24, 44, 42, 9) +
    np('m', 'M44 48H52L57 37L64 56L68 48H76') +
    nr('c', 52, 29, 16, 3, 1.5) +
    nr('s', 88, 38, 5, 12, 2),
  printer:
    nr('s', 34, 4, 52, 28, 2) +
    nr('b', 10, 28, 100, 40, 7) +
    nr('d', 28, 54, 64, 7, 2) +
    nr('g', 32, 58, 56, 28, 2) +
    nr('c', 40, 66, 34, 3, 1.5) +
    nr('p', 40, 74, 22, 3, 1.5) +
    no('e', 98, 38, 3) +
    no('y', 88, 38, 3) +
    nr('s', 20, 37, 24, 3, 1.5),
  television:
    nr('b', 4, 8, 112, 68, 4) +
    nr('g', 9, 13, 102, 58, 2) +
    np('p', 'M50 28L76 42L50 56Z') +
    nr('s', 20, 63, 80, 2.6, 1.3) +
    nr('y', 20, 63, 34, 2.6, 1.3) +
    np('l', 'M34 77L28 87M86 77L92 87'),
  card:
    np('b', 'M30 6H76L94 24V80Q94 87 87 87H33Q26 87 26 80V10Q26 6 30 6Z') +
    nn(6, i => nr('y', 35 + i * 7.5, 12, 4, 14, 1)) +
    nr('g', 35, 38, 50, 38, 3) +
    nr('c', 42, 47, 26, 4, 2) +
    nr('p', 42, 56, 16, 4, 2) +
    nr('s', 42, 65, 34, 3, 1.5),
}
const ramStick = (y, x) =>
  `<g transform="translate(${x} ${y})">` +
  nr('b', 2, 2, 112, 34, 3) +
  nn(8, i => nr('d', 9 + i * 12.6, 9, 9, 14, 1) + nr(i % 2 ? 'p' : 'c', 9 + i * 12.6, 9, 9, 2.4, 1)) +
  nr('y', 6, 29, 48, 6) +
  nr('y', 60, 29, 50, 6) +
  nn(20, i => nr('d', 9 + i * 5.2, 29, 1.2, 6)) +
  '</g>'
NEON.ram = ramStick(50, 2)
const neonPic = (k, n = 1, lvl) => {
  let w = 120,
    h = 90,
    g = NEON[k] || NEON.other
  if (k === 'ram') {
    w = 118 + (n - 1) * 6
    h = 40 + (n - 1) * 18
    g = nn(n, i => ramStick(i * 18, (n - 1 - i) * 6))
  }
  if (k === 'bat') {
    const c = lvl < 70 ? 'p' : 'e',
      f = Math.max(1, Math.round(lvl / 10))
    g =
      nr('b', 6, 34, 98, 52, 8) +
      nr('c', 105, 49, 9, 22, 3) +
      nn(10, i => nr(i < f ? c : 'd', 14 + i * 8.4, 43, 6, 34, 1.5))
  }
  return { w, h, g }
}
const cells = (a, ox = 0, oy = 0) =>
  a
    .map((l, y) =>
      [...l]
        .map((c, x) =>
          c === '.' ? '' : `<rect x="${x + ox}" y="${y + oy}" width="1.02" height="1.02" fill="${PAL[c]}"/>`,
        )
        .join(''),
    )
    .join('')
/** One drawing: its size and the inside of its svg. count is for memory sticks, level for a battery. */
export const drawing = (name, neon, count = 1, level = 100) => {
  if (neon) {
    const { w, h, g } = neonPic(name === 'battery' ? 'bat' : name, count, level)
    return { w, h, html: g }
  }
  let a = ART[name] || ART.other
  if (name === 'battery') {
    const f = Math.max(1, Math.round((level / 100) * 14))
    a = a.map(r => r.replace(/m+/, m => (level < 70 ? 'c' : 'm').repeat(f) + 'x'.repeat(m.length - f)))
  }
  const w = a[0].length + (count - 1) * 2,
    h = a.length + (count - 1) * 5
  return { w, h, html: Array.from({ length: count }, (_, i) => cells(a, (count - 1 - i) * 2, i * 5)).join('') }
}
/** The picture of a device or drive from a set made by others, on the same canvas as the drawings. Nothing if the set has none. */
export const fromSet = (set, name) => {
  const s = ICON_SETS[set]
  let g = s?.icons[name]
  if (g?.startsWith('=')) g = s.icons[g.slice(1)]
  // 80 high, standing on the same line as the drawings
  return g ? { w: 120, h: 90, html: `<g transform="translate(20 8) scale(${80 / s.size})">${g}</g>` } : null
}
/** The skyline is a fixed pattern, so it never jumps when the page redraws. */
let cityArt = ''
export const city = () => {
  if (cityArt) return cityArt
  let k = 7
  const rnd = n => (k = (k * 73 + 41) % 997) % n,
    row = (f, lo, hi, win) => {
      let x = -10,
        o = ''
      while (x < 3210) {
        const w = 46 + rnd(60),
          h = lo + rnd(hi - lo),
          y = 400 - h
        o += `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="${f}"/>`
        if (rnd(3) === 0) o += `<rect x="${x + w / 2 - 1.5}" y="${y - 26}" width="3" height="26" fill="${f}"/>`
        if (win)
          for (let a = x + 8; a < x + w - 10; a += 13)
            for (let b = y + 12; b < 392; b += 17)
              if (rnd(5) === 0)
                o += `<rect x="${a}" y="${b}" width="6" height="8" fill="${['#e8cd80', '#72c5da', '#d88fb4'][rnd(3)]}" opacity=".75"/>`
        x += w + rnd(9)
      }
      return o
    }
  return (cityArt = `${row('#5d3d78', 190, 360)}${row('#402f68', 110, 290, 1)}${row('#2a2349', 30, 150, 1)}`)
}
