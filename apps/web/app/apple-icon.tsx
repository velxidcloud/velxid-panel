import { ImageResponse } from "next/og";

export const size = { width: 180, height: 180 };
export const contentType = "image/png";

/** Ikon layar utama iOS/Android (PNG) Velxid Panel. */
export default function AppleIcon() {
  return new ImageResponse(
    (
      <div style={{ width: "100%", height: "100%", display: "flex", alignItems: "center", justifyContent: "center", background: "#090a0d" }}>
        <svg width="132" height="132" viewBox="0 0 48 48" fill="none">
          <polygon points="24,6 39,14.5 39,33.5 24,42 9,33.5 9,14.5" stroke="#eceef2" strokeWidth="2" fill="#090a0d" />
          <path d="M16 17 L24 32 L32 17" stroke="#00f0ff" strokeWidth="3.2" strokeLinecap="round" strokeLinejoin="round" />
          <circle cx="24" cy="16" r="2" fill="#8b5cf6" />
        </svg>
      </div>
    ),
    size,
  );
}
