import { cn } from "@/lib/utils";
import type { Status } from "@/lib/types";

const MAP: Record<Status, { label: string; cls: string; dot: string; pulse?: boolean }> = {
  RUNNING: { label: "Berjalan", cls: "text-emerald-600 dark:text-emerald-400 bg-emerald-500/10 border-emerald-500/25", dot: "bg-emerald-500", pulse: true },
  OFFLINE: { label: "Mati", cls: "text-slate-600 dark:text-slate-400 bg-slate-500/10 border-slate-500/20", dot: "bg-slate-400" },
  STARTING: { label: "Memulai", cls: "text-amber-600 dark:text-amber-400 bg-amber-500/10 border-amber-500/25", dot: "bg-amber-500", pulse: true },
  STOPPING: { label: "Menghentikan", cls: "text-amber-600 dark:text-amber-400 bg-amber-500/10 border-amber-500/25", dot: "bg-amber-500", pulse: true },
  INSTALLING: { label: "Menginstal", cls: "text-blue-600 dark:text-blue-400 bg-blue-500/10 border-blue-500/25", dot: "bg-blue-500", pulse: true },
  INSTALL_FAILED: { label: "Instal gagal", cls: "text-red-600 dark:text-red-400 bg-red-500/10 border-red-500/25", dot: "bg-red-500" },
  ERROR: { label: "Error", cls: "text-red-600 dark:text-red-400 bg-red-500/10 border-red-500/25", dot: "bg-red-500" },
};

export function StatusBadge({ status, className }: { status: Status; className?: string }) {
  const m = MAP[status] ?? MAP.OFFLINE;
  return (
    <span className={cn("inline-flex items-center gap-1.5 rounded-md border px-2 py-0.5 text-xs font-medium", m.cls, className)}>
      <span className={cn("h-1.5 w-1.5 rounded-full", m.dot, m.pulse && "animate-pulse")} aria-hidden />
      {m.label}
    </span>
  );
}

export function Pill({ children, tone = "muted", className }: { children: React.ReactNode; tone?: "muted" | "ok" | "warn" | "bad" | "info"; className?: string }) {
  const t = {
    muted: "text-muted bg-fg/[0.05] border-fg/10",
    ok: "text-emerald-600 dark:text-emerald-400 bg-emerald-500/10 border-emerald-500/25",
    warn: "text-amber-600 dark:text-amber-400 bg-amber-500/10 border-amber-500/25",
    bad: "text-red-600 dark:text-red-400 bg-red-500/10 border-red-500/25",
    info: "text-blue-600 dark:text-blue-400 bg-blue-500/10 border-blue-500/25",
  }[tone];
  return <span className={cn("inline-flex items-center gap-1 rounded-md border px-2 py-0.5 text-xs font-medium", t, className)}>{children}</span>;
}
