"use client";
import { AnimatePresence, motion } from "framer-motion";
import { ChevronsLeft, ChevronsRight, FileClock, KeyRound, LayoutDashboard, LogOut, Menu, MapPin, Search, Server, ShieldCheck, Egg, Users, UserCircle, X, HardDrive } from "lucide-react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import * as React from "react";
import type { Me } from "@/lib/types";
import { api } from "@/lib/client";
import { APP_VERSION } from "@/lib/version";
import { cn } from "@/lib/utils";
import { CommandPalette } from "./command-palette";
import { Logo } from "./logo";
import { ThemeToggle } from "./theme";
import { UserProvider } from "./user-context";
import { Button } from "./ui/button";

const MAIN = [
  { href: "/dashboard", label: "Dashboard", icon: LayoutDashboard },
  { href: "/account", label: "Akun & 2FA", icon: UserCircle },
  { href: "/account/api", label: "API Key", icon: KeyRound },
];
const ADMIN = [
  { href: "/admin/servers", label: "Server", icon: Server },
  { href: "/admin/nodes", label: "Node", icon: HardDrive },
  { href: "/admin/locations", label: "Lokasi", icon: MapPin },
  { href: "/admin/eggs", label: "Egg", icon: Egg },
  { href: "/admin/users", label: "Pengguna", icon: Users },
  { href: "/admin/audit", label: "Log audit", icon: FileClock },
];

function NavItem({ href, label, icon: Icon, collapsed, active, onClick }: { href: string; label: string; icon: React.ElementType; collapsed: boolean; active: boolean; onClick?: () => void }) {
  return (
    <Link
      href={href}
      onClick={onClick}
      title={collapsed ? label : undefined}
      aria-label={collapsed ? label : undefined}
      aria-current={active ? "page" : undefined}
      className={cn(
        "group relative flex items-center gap-2.5 rounded-lg px-2.5 py-2 text-sm font-medium transition-colors",
        active ? "bg-fg/[0.07] text-fg" : "text-muted hover:bg-fg/[0.04] hover:text-fg",
      )}
    >
      {active && <span className="absolute left-0 top-1.5 bottom-1.5 w-[3px] rounded-r-full bg-blue-500" aria-hidden />}
      <Icon className={cn("h-4 w-4 shrink-0", active ? "text-blue-500" : "text-muted group-hover:text-fg")} aria-hidden />
      {!collapsed && <span className="truncate">{label}</span>}
    </Link>
  );
}

export function AppShell({ user, children }: { user: Me; children: React.ReactNode }) {
  const path = usePathname();
  const [collapsed, setCollapsed] = React.useState(false);
  const [mobile, setMobile] = React.useState(false);
  const [palette, setPalette] = React.useState(false);
  const activeHref = [...MAIN, ...ADMIN].map((n) => n.href).filter((h) => path === h || path.startsWith(h + "/")).sort((a, b) => b.length - a.length)[0];

  React.useEffect(() => {
    try { setCollapsed(localStorage.getItem("velxid-sidebar") === "1"); } catch { /* abaikan */ }
  }, []);
  React.useEffect(() => setMobile(false), [path]);
  const toggle = () => setCollapsed((c) => { try { localStorage.setItem("velxid-sidebar", c ? "0" : "1"); } catch { /* abaikan */ } return !c; });

  const nav = (isCollapsed: boolean, onClick?: () => void) => (
    <nav className="flex min-h-0 flex-1 flex-col gap-0.5 overflow-y-auto overscroll-contain px-2.5 py-3" aria-label="Navigasi utama">
      {MAIN.map((n) => <NavItem key={n.href} {...n} collapsed={isCollapsed} active={activeHref === n.href} onClick={onClick} />)}
      {user.role === "ADMIN" && (
        <>
          <div className={cn("mt-5 flex items-center gap-1.5 px-2.5 pb-1.5 text-[11px] font-semibold uppercase tracking-wider text-muted/70", isCollapsed && "justify-center px-0")}>
            <ShieldCheck className="h-3.5 w-3.5" aria-hidden />
            {!isCollapsed && "Administrasi"}
          </div>
          {ADMIN.map((n) => <NavItem key={n.href} {...n} collapsed={isCollapsed} active={activeHref === n.href} onClick={onClick} />)}
        </>
      )}
    </nav>
  );

  const logout = async () => {
    await api("/api/auth/logout", { method: "POST" }).catch(() => undefined);
    location.href = "/login";
  };

  return (
    <UserProvider value={user}>
      <div className="flex h-dvh overflow-hidden bg-bg">
        {/* sidebar desktop */}
        <aside
          className={cn(
            "hidden h-dvh shrink-0 flex-col overflow-hidden border-r border-fg/[0.08] bg-surface transition-[width] duration-200 md:flex",
            collapsed ? "w-[68px]" : "w-60",
          )}
        >
          <div className={cn("flex h-14 shrink-0 items-center border-b border-fg/[0.08] px-4", collapsed && "justify-center px-0")}>
            <Logo collapsed={collapsed} />
          </div>
          {nav(collapsed)}
          <div className="shrink-0 border-t border-fg/[0.08] p-2.5">
            <Button variant="ghost" size="sm" className="w-full justify-center" onClick={toggle} aria-label={collapsed ? "Perluas sidebar" : "Ciutkan sidebar"} aria-expanded={!collapsed}>
              {collapsed ? <ChevronsRight className="h-4 w-4" aria-hidden /> : <><ChevronsLeft className="h-4 w-4" aria-hidden /> Ciutkan</>}
            </Button>
          </div>
        </aside>

        {/* sidebar mobile (drawer) */}
        <AnimatePresence>
          {mobile && (
            <motion.div className="fixed inset-0 z-40 md:hidden" initial={{ opacity: 0 }} animate={{ opacity: 1 }} exit={{ opacity: 0 }}>
              <div className="absolute inset-0 bg-black/50" onClick={() => setMobile(false)} aria-hidden />
              <motion.aside
                initial={{ x: -272 }}
                animate={{ x: 0 }}
                exit={{ x: -272 }}
                transition={{ duration: 0.2, ease: "easeOut" }}
                className="absolute inset-y-0 left-0 flex h-dvh w-68 flex-col overflow-hidden border-r border-fg/[0.08] bg-surface"
                role="dialog"
                aria-modal="true"
                aria-label="Menu navigasi"
              >
                <div className="flex h-14 shrink-0 items-center justify-between border-b border-fg/[0.08] px-4">
                  <Logo />
                  <Button variant="ghost" size="icon" onClick={() => setMobile(false)} aria-label="Tutup menu"><X className="h-4 w-4" aria-hidden /></Button>
                </div>
                {nav(false, () => setMobile(false))}
              </motion.aside>
            </motion.div>
          )}
        </AnimatePresence>

        <div className="flex min-w-0 flex-1 flex-col">
          {/* topbar */}
          <header className="relative z-30 flex h-14 shrink-0 items-center gap-3 border-b border-fg/[0.08] bg-surface px-4 sm:px-6">
            <Button variant="ghost" size="icon" className="md:hidden" onClick={() => setMobile(true)} aria-label="Buka menu"><Menu className="h-5 w-5" aria-hidden /></Button>
            <button
              onClick={() => setPalette(true)}
              className="flex h-9 min-w-0 flex-1 items-center gap-2.5 rounded-lg border border-fg/[0.08] bg-bg px-3 text-left text-sm text-muted transition-colors hover:border-fg/20 sm:max-w-xs"
              aria-label="Buka pencarian dan perintah"
            >
              <Search className="h-3.5 w-3.5 shrink-0" aria-hidden />
              <span className="flex-1 truncate text-xs sm:text-sm">Cari server atau perintah…</span>
              <kbd className="hidden rounded border border-fg/12 bg-surface px-1.5 py-0.5 font-mono text-[10px] text-muted sm:block">Ctrl K</kbd>
            </button>
            <div className="ml-auto flex shrink-0 items-center gap-2">
              <ThemeToggle />
              <div className="hidden items-center gap-2.5 border-l border-fg/[0.08] pl-3 sm:flex">
                <div className="grid h-8 w-8 place-items-center rounded-lg bg-fg/[0.08] text-xs font-semibold text-fg" aria-hidden>
                  {user.username[0]?.toUpperCase()}
                </div>
                <div className="leading-tight">
                  <div className="max-w-[10rem] truncate text-sm font-medium text-fg">{user.username}</div>
                  <div className="text-[11px] text-muted">{user.role === "ADMIN" ? "Administrator" : "Pengguna"}</div>
                </div>
              </div>
              <Button variant="ghost" size="icon" onClick={logout} aria-label="Keluar"><LogOut className="h-4 w-4" aria-hidden /></Button>
            </div>
          </header>

          <main id="konten" className="relative min-h-0 min-w-0 flex-1 overflow-y-auto overscroll-contain" style={{ scrollPaddingTop: 16 }}>
            <div className="mx-auto w-full max-w-6xl px-4 py-6 sm:px-6 lg:py-8">{children}</div>
            <footer className="mx-auto flex w-full max-w-6xl flex-wrap items-center justify-between gap-2 border-t border-fg/[0.06] px-4 py-4 text-xs text-muted sm:px-6">
              <div className="flex items-center gap-2">
                <span className="font-mono text-[11px] font-semibold tracking-widest text-fg/70">VELXID</span>
                <span className="text-fg/20">·</span>
                <span>Velxid Panel v{APP_VERSION}</span>
              </div>
              <span className="text-[11px] text-muted/80">Powered by Velxid</span>
            </footer>
            {/* Watermark sudut halus Velxid */}
            <div aria-hidden className="velxid-watermark fixed bottom-3 right-4 z-10 hidden items-center gap-1.5 font-mono text-[11px] font-semibold tracking-[0.22em] text-fg/[0.09] sm:flex">
              VELXID
            </div>
          </main>
        </div>
      </div>
      <CommandPalette open={palette} setOpen={setPalette} />
    </UserProvider>
  );
}
