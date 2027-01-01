"use client";
import { cva, type VariantProps } from "class-variance-authority";
import { Loader2 } from "lucide-react";
import * as React from "react";
import { cn } from "@/lib/utils";

const button = cva(
  "inline-flex items-center justify-center gap-2 rounded-lg text-sm font-medium transition-colors duration-150 disabled:pointer-events-none disabled:opacity-50 select-none whitespace-nowrap focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-blue-500",
  {
    variants: {
      variant: {
        primary: "bg-blue-600 text-white hover:bg-blue-500 active:bg-blue-700",
        outline: "border border-fg/12 bg-surface text-fg hover:border-fg/25 hover:bg-fg/[0.04]",
        ghost: "text-muted hover:bg-fg/[0.06] hover:text-fg",
        danger: "bg-red-600 text-white hover:bg-red-500 active:bg-red-700",
        success: "bg-emerald-600 text-white hover:bg-emerald-500 active:bg-emerald-700",
      },
      size: { sm: "h-8 px-3 text-xs", md: "h-9 px-3.5", lg: "h-11 px-5 text-sm", icon: "h-9 w-9" },
    },
    defaultVariants: { variant: "outline", size: "md" },
  },
);

export interface ButtonProps extends React.ButtonHTMLAttributes<HTMLButtonElement>, VariantProps<typeof button> {
  loading?: boolean;
}

export const Button = React.forwardRef<HTMLButtonElement, ButtonProps>(function Button(
  { className, variant, size, loading, children, disabled, type = "button", ...props },
  ref,
) {
  return (
    <button ref={ref} type={type} className={cn(button({ variant, size }), className)} disabled={disabled || loading} aria-busy={loading || undefined} {...props}>
      {loading ? <Loader2 className="h-4 w-4 animate-spin" aria-hidden /> : children}
    </button>
  );
});
