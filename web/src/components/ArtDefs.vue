<template>
  <!-- the two fills the neon drawings share; needed once per page -->
  <svg width="0" height="0" class="absolute" aria-hidden="true">
    <defs>
      <linearGradient id="neon-body" x1="0" y1="0" x2="0" y2="1">
        <stop offset="0" stop-color="var(--ink-8)" />
        <stop offset="1" stop-color="var(--ink-9)" />
      </linearGradient>
      <linearGradient id="neon-glass" x1="0" y1="0" x2="1" y2="1">
        <stop offset="0" stop-color="color-mix(in oklab, var(--ink-3) 45%, var(--ink-9))" />
        <stop offset="1" stop-color="var(--ink-9)" />
      </linearGradient>
    </defs>
  </svg>
</template>
