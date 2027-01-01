import type { MetadataRoute } from "next";

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "Velxid Panel",
    short_name: "Velxid",
    description: "Panel pengelolaan server game dan bot native tanpa Docker.",
    start_url: "/dashboard",
    display: "standalone",
    background_color: "#090a0d",
    theme_color: "#090a0d",
    icons: [{ src: "/icon.svg", sizes: "any", type: "image/svg+xml" }],
  };
}
