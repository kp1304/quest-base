// Bytes as text for a web address: base64 with - and _ and without = at the end. The server has the same
// two in web.php.
export const base64url = (b: ArrayBuffer | null) =>
  btoa(String.fromCharCode(...new Uint8Array(b || new ArrayBuffer(0))))
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=/g, '')
export const readBase64url = (t: string) =>
  Uint8Array.from(atob(t.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0))
