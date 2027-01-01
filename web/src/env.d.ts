/// <reference types="vite/client" />
declare const __APP_VERSION__: string
declare module '*.vue' {
  import type { DefineComponent } from 'vue'
  const c: DefineComponent<any, any, any>
  export default c
}
