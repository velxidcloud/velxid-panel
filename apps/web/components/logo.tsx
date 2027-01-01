"use client";
import { cn } from "@/lib/utils";

/** Logo Velxid: monogram V geometris bersih tanpa efek neon. */
export function LogoMark({ size = 32 }: { size?: number }) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 36 36"
      fill="none"
      aria-hidden
      className="shrink-0"
    >
      <rect width="36" height="36" rx="9" fill="#2563eb" />
      <path
        d="M10.5 11.5L18 25.5L25.5 11.5"
        stroke="#ffffff"
        strokeWidth="3"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      <circle cx="18" cy="11.5" r="1.75" fill="#93c5fd" />
    </svg>
  );
}

export function Logo({ className, collapsed }: { className?: string; collapsed?: boolean }) {
  return (
    <div className={cn("flex items-center gap-2.5", className)}>
      <LogoMark size={30} />
      {!collapsed && (
        <div className="flex items-baseline gap-1.5 leading-none">
          <span className="text-[17px] font-semibold tracking-tight text-fg">Velxid</span>
          <span className="rounded border border-fg/10 bg-fg/[0.04] px-1.5 py-0.5 font-mono text-[10px] font-medium uppercase tracking-wider text-muted">
            Panel
          </span>
        </div>
      )}
    </div>
  );
}
