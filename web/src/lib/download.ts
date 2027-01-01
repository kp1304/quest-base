/** Saves a text as a file, as if somebody pressed a download link. */
export const download = (name: string, text: string, type: string) => {
  const a = document.createElement('a')
  a.href = URL.createObjectURL(new Blob([text], { type }))
  a.download = name
  a.click()
  setTimeout(() => URL.revokeObjectURL(a.href), 10000) // gives the memory back, when the browser is done with it
}
