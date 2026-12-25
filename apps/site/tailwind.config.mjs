/** @type {import('tailwindcss').Config} */
export default {
  content: ["./src/**/*.{astro,html,js,jsx,md,mdx,svelte,ts,tsx,vue}"],
  theme: {
    extend: {
      colors: {
        stone: "#F3F2EE",
        paper: "#FFFFFF",
        well: "#E8E6E0",
        track: "#ECEAE3",
        hairline: "#DFDDD6",
        obsidian: "#141414",
        "obsidian-surface": "#1E1E20",
        "muted-graph": "#6E6D68",
        whisper: "#9A9892",
        emerald: "#22C55E",
        gold: "#C9A24B",
        "gold-deep": "#8A691E",
        "gold-soft": "#F3E6C3",
        coral: "#F04438",
      },
      fontFamily: {
        headline: ['"Geist"', '"IBM Plex Sans"', "ui-sans-serif", "system-ui", "sans-serif"],
        body: ['"Geist"', '"IBM Plex Sans"', "ui-sans-serif", "system-ui", "sans-serif"],
        serif: ['"Instrument Serif"', "serif"],
        mono: ['"JetBrains Mono"', '"IBM Plex Mono"', "ui-monospace", "SFMono-Regular", "monospace"],
      },
    },
  },
  plugins: [],
};
