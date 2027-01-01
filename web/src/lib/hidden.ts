// Many computers keep the names in known_hosts scrambled, as |1|salt|hash. Nobody can read such a name
// back, but you can scramble a name you do know with the same salt and see whether it is the same.
// That is what this does, with the addresses in your own home. Nothing leaves the page.

/** One step of SHA-1: 64 bytes go in, and the five numbers in `h` change. */
const step = (h: number[], block: Uint8Array): number[] => {
  const w = new Int32Array(80)
  for (let i = 0; i < 16; i++)
    w[i] = (block[i * 4] << 24) | (block[i * 4 + 1] << 16) | (block[i * 4 + 2] << 8) | block[i * 4 + 3]
  for (let i = 16; i < 80; i++) {
    const x = w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16]
    w[i] = (x << 1) | (x >>> 31)
  }
  let [a, b, c, d, e] = h
  for (let i = 0; i < 80; i++) {
    const [f, k] =
      i < 20
        ? [(b & c) | (~b & d), 0x5a827999]
        : i < 40
          ? [b ^ c ^ d, 0x6ed9eba1]
          : i < 60
            ? [(b & c) | (b & d) | (c & d), 0x8f1bbcdc]
            : [b ^ c ^ d, 0xca62c1d6]
    const t = (((a << 5) | (a >>> 27)) + f + e + k + w[i]) | 0
    e = d
    d = c
    c = (b << 30) | (b >>> 2)
    b = a
    a = t
  }
  return [(h[0] + a) | 0, (h[1] + b) | 0, (h[2] + c) | 0, (h[3] + d) | 0, (h[4] + e) | 0]
}
const START = [0x67452301, 0xefcdab89 | 0, 0x98badcfe | 0, 0x10325476, 0xc3d2e1f0 | 0]
/** The rest of a text after one block of 64 bytes that `h` has had already. */
const finish = (h: number[], text: Uint8Array) => {
  const all = new Uint8Array(Math.ceil((text.length + 9) / 64) * 64)
  all.set(text)
  all[text.length] = 0x80
  new DataView(all.buffer).setUint32(all.length - 4, (64 + text.length) * 8)
  for (let i = 0; i < all.length; i += 64) h = step(h, all.subarray(i, i + 64))
  return h
}
const toBytes = (h: number[]) => {
  const out = new Uint8Array(20)
  const view = new DataView(out.buffer)
  h.forEach((x, i) => view.setInt32(i * 4, x))
  return out
}
const unbase = (s: string) => Uint8Array.from(atob(s), c => c.charCodeAt(0))

export const isHidden = (name: string) => name.startsWith('|1|')

/** Which of `names` this scrambled one is, or nothing. */
export const reveal = (hidden: string, names: string[]): string => {
  try {
    const [, , salt, hash] = hidden.split('|')
    const key = unbase(salt)
    const want = new DataView(unbase(hash).buffer)
    const pad = (x: number) =>
      step(
        START,
        Uint8Array.from({ length: 64 }, (_, i) => (key[i] || 0) ^ x),
      )
    const inner = pad(0x36)
    const outer = pad(0x5c)
    const utf8 = new TextEncoder()
    return (
      names.find(n => {
        const h = finish(outer, toBytes(finish(inner, utf8.encode(n))))
        return h.every((x, i) => x === want.getInt32(i * 4))
      }) || ''
    )
  } catch {
    return '' // not a scrambled name after all
  }
}
