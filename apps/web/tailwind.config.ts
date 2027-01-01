import type { Config } from "tailwindcss";

const config: Config = {
  darkMode: "class",
  content: ["./app/**/*.{ts,tsx}", "./components/**/*.{ts,tsx}", "./lib/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        bg: "rgb(var(--bg) / <alpha-value>)",
        fg: "rgb(var(--fg) / <alpha-value>)",
        muted: "rgb(var(--muted) / <alpha-value>)",
        surface: "rgb(var(--surface) / <alpha-value>)",
        // Aksen utama Velxid: biru slate profesional (tetap kompatibel dengan kelas lama)
        neon: { cyan: "#3b82f6", violet: "#6366f1", pink: "#60a5fa" },
        brand: {
          DEFAULT: "#2563eb",
          hover: "#3b82f6",
          soft: "rgb(59 130 246 / 0.12)",
        },
      },
      fontFamily: {
        sans: ["Inter", "ui-sans-serif", "system-ui", "-apple-system", "sans-serif"],
        display: ["Inter", "ui-sans-serif", "system-ui", "-apple-system", "sans-serif"],
        mono: ['"JetBrains Mono"', "ui-monospace", "SFMono-Regular", "Menlo", "monospace"],
      },
      boxShadow: {
        card: "0 1px 2px rgb(0 0 0 / 0.06)",
        glow: "0 1px 2px rgb(0 0 0 / 0.12)",
        "glow-violet": "0 1px 2px rgb(0 0 0 / 0.12)",
        "glow-pink": "0 1px 2px rgb(0 0 0 / 0.12)",
      },
      keyframes: {
        shimmer: { "100%": { transform: "translateX(100%)" } },
      },
      animation: {
        shimmer: "shimmer 1.6s infinite",
      },
    },
  },
  plugins: [],
};

export default config;
