"use client";
import { motion } from "framer-motion";
import * as React from "react";
import { cn } from "@/lib/utils";

export function Tabs({ tabs, value, onChange, id }: { tabs: { key: string; label: string; icon?: React.ReactNode }[]; value: string; onChange: (k: string) => void; id: string }) {
  return (
    <div role="tablist" className="inline-flex w-full max-w-full gap-1 overflow-x-auto rounded-lg border border-fg/[0.08] bg-surface p-1 sm:w-auto">
      {tabs.map((t) => {
        const active = value === t.key;
        return (
          <button
            key={t.key}
            role="tab"
            aria-selected={active}
            onClick={() => onChange(t.key)}
            className={cn(
              "relative flex items-center gap-2 rounded-md px-3.5 py-1.5 text-sm font-medium transition-colors whitespace-nowrap",
              active ? "text-fg" : "text-muted hover:text-fg",
            )}
          >
            {active && (
              <motion.span
                layoutId={`tab-${id}`}
                className="absolute inset-0 rounded-md bg-fg/[0.08] ring-1 ring-inset ring-fg/[0.08]"
                transition={{ type: "spring", damping: 32, stiffness: 420 }}
              />
            )}
            <span className="relative flex items-center gap-2">
              {t.icon}
              {t.label}
            </span>
          </button>
        );
      })}
    </div>
  );
}
