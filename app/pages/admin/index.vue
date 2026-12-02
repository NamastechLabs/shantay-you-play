<script setup lang="ts">
// The judges' panel moved to /admin/runways; keep old links and bookmarks working
definePageMeta({ middleware: 'jurado', redirect: '/admin/runways' })
</script>

<template>
  <div />
</template>
