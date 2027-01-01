// velxid-daemon: agen node native (tanpa Docker) yang terhubung KELUAR ke Velxid Panel.
package main

import (
	"context"
	"flag"
	"fmt"
	"log"
	"os"
	"os/signal"
	"syscall"

	"velxid/daemon/internal/config"
)

var version = "0.3.21"

func main() {
	cfgPath := flag.String("config", "/etc/velxid/daemon.json", "lokasi file konfigurasi")
	showVersion := flag.Bool("version", false, "tampilkan versi lalu keluar")
	flag.Parse()
	if *showVersion {
		fmt.Println("velxid-daemon", version)
		return
	}
	log.SetFlags(log.LstdFlags)
	log.SetPrefix("[velxid-daemon] ")

	if st, err := os.Stat(*cfgPath); err == nil && st.Mode().Perm()&0o077 != 0 {
		log.Printf("peringatan: %s dapat dibaca user lain (jalankan: chmod 600)", *cfgPath)
	}
	cfg, err := config.Load(*cfgPath)
	if err != nil {
		log.Fatalf("gagal memuat konfigurasi: %v", err)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	mgr := NewManager(cfg)
	panel := NewPanel(cfg, mgr)
	mgr.SetSender(panel)
	if err := mgr.Init(ctx); err != nil {
		log.Printf("peringatan: inisialisasi manager: %v", err)
	}
	log.Printf("velxid-daemon %s (mode native tanpa Docker) berjalan; panel: %s", version, cfg.PanelURL)
	panel.Run(ctx)
	log.Printf("berhenti")
}
