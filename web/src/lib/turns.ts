// Lets only a few things happen at once. Every picture keeps one worker of the server busy while it is fetched.
const MOST = 4
let busy = 0
const waiting: (() => void)[] = []
const next = () => {
  while (busy < MOST && waiting.length) {
    busy++
    waiting.shift()!()
  }
}
/** Starts `work` when it is its turn. Call what you get back when it is done, or no longer needed. */
export const inTurn = (work: () => void) => {
  let state = 'waiting'
  const start = () => {
    state = 'busy'
    work()
  }
  waiting.push(start)
  next()
  return () => {
    if (state === 'busy') busy--
    else if (state === 'waiting') waiting.splice(waiting.indexOf(start), 1)
    state = 'done'
    next()
  }
}
