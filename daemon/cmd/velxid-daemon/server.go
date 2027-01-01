package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"velxid/daemon/internal/files"
	"velxid/daemon/internal/runner"
)

// Alloc satu pasangan IP:port yang dialokasikan ke server.
type Alloc struct {
	IP   string `json:"ip"`
	Port int    `json:"port"`
}

// ServerCfg konfigurasi server yang dikirim panel.
type ServerCfg struct {
	ID            string            `json:"serverId"`
	ShortID       string            `json:"shortId"`
	Name          string            `json:"name"`
	Image         string            `json:"image"`
	Startup       string            `json:"startup"`
	StopType      string            `json:"stopType"`
	StopValue     string            `json:"stopValue"`
	DoneRegex     string            `json:"doneRegex"`
	Env           map[string]string `json:"env"`
	MemoryMb      int64             `json:"memoryMb"`
	SwapMb        int64             `json:"swapMb"`
	CPUPercent    int64             `json:"cpuPercent"`
	DiskMb        int64             `json:"diskMb"`
	PidsLimit     int64             `json:"pidsLimit"`
	Allocations   []Alloc           `json:"allocations"`
	Primary       Alloc             `json:"primary"`
	InstallImage  string            `json:"installImage"`
	InstallScript string            `json:"installScript"`
	Denylist      []string          `json:"denylist"`
	UploadLimitMb int64             `json:"uploadLimitMb"`
}

type persisted struct {
	Cfg       ServerCfg `json:"cfg"`
	Desired   bool      `json:"desired"`
	Installed bool      `json:"installed"`
}

var (
	reUUID   = regexp.MustCompile(`^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$`)
	reShort  = regexp.MustCompile(`^[0-9a-f]{8}$`)
	reEnvKey = regexp.MustCompile(`^[A-Z_][A-Z0-9_]{0,63}$`)
	reImage  = regexp.MustCompile(`^[a-zA-Z0-9][a-zA-Z0-9._/:@-]{0,254}$`)
	reTpl    = regexp.MustCompile(`\{\{[A-Z0-9_]+\}\}`)
	reSignal = regexp.MustCompile(`^SIG[A-Z0-9]{2,10}$`)
	reANSI   = regexp.MustCompile(`\x1b\[[0-9;?]*[a-zA-Z]`)
)

func validateCfg(c *ServerCfg) error {
	if !reUUID.MatchString(c.ID) {
		return errors.New("serverId tidak valid")
	}
	if !reShort.MatchString(c.ShortID) {
		return errors.New("shortId tidak valid")
	}
	if c.Image != "" && !reImage.MatchString(c.Image) {
		return errors.New("nama runtime/image tidak valid")
	}
	if c.InstallImage != "" && !reImage.MatchString(c.InstallImage) {
		return errors.New("runtime/image instalasi tidak valid")
	}
	// 0 = tanpa batas (seperti Pterodactyl). Swap -1 = swap tanpa batas, 0 = tanpa swap.
	if c.MemoryMb != 0 && (c.MemoryMb < 16 || c.MemoryMb > 4194304) {
		return errors.New("batas memori tidak valid")
	}
	if c.SwapMb < -1 || c.SwapMb > 4194304 {
		return errors.New("batas swap tidak valid")
	}
	if c.CPUPercent != 0 && (c.CPUPercent < 5 || c.CPUPercent > 6400) {
		return errors.New("batas CPU tidak valid")
	}
	if c.DiskMb < 0 {
		return errors.New("batas disk tidak valid")
	}
	if c.PidsLimit <= 0 {
		c.PidsLimit = 512
	}
	if len(c.Startup) == 0 || len(c.Startup) > 4096 {
		return errors.New("startup command tidak valid")
	}
	if c.StopType != "COMMAND" && c.StopType != "SIGNAL" {
		return errors.New("stopType tidak valid")
	}
	if len(c.InstallScript) > 65536 {
		return errors.New("skrip instalasi terlalu besar")
	}
	for k, v := range c.Env {
		if !reEnvKey.MatchString(k) {
			return fmt.Errorf("nama variabel env tidak valid: %q", k)
		}
		if len(v) > 4096 || strings.ContainsRune(v, 0) {
			return fmt.Errorf("nilai env %s tidak valid", k)
		}
	}
	if len(c.Allocations) == 0 {
		return errors.New("server butuh minimal satu alokasi port")
	}
	for _, a := range c.Allocations {
		if net.ParseIP(a.IP) == nil || a.Port < 1 || a.Port > 65535 {
			return errors.New("alokasi IP/port tidak valid")
		}
	}
	if net.ParseIP(c.Primary.IP) == nil || c.Primary.Port < 1 || c.Primary.Port > 65535 {
		return errors.New("alokasi utama tidak valid")
	}
	if c.DoneRegex != "" {
		if _, err := regexp.Compile(c.DoneRegex); err != nil {
			return errors.New("doneRegex tidak valid")
		}
	}
	if c.UploadLimitMb <= 0 {
		c.UploadLimitMb = 100
	}
	return nil
}

// Server mengelola satu server game/bot secara native tanpa Docker.
type Server struct {
	m   *Manager
	id  string
	dir string
	con *Console

	opMu sync.Mutex // serialisasi operasi power/instal

	mu          sync.Mutex
	cfg         ServerCfg
	doneRe      *regexp.Regexp
	status      string
	desired     bool
	installed   bool
	proc        *runner.Process
	exited      chan struct{}
	cancelStats context.CancelFunc

	subscribed atomic.Bool
	diskBytes  atomic.Int64
}

func (s *Server) config() ServerCfg {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.cfg
}

func (s *Server) getStatus() string {
	s.mu.Lock()
	defer s.mu.Unlock()
	return s.status
}

func (s *Server) setStatus(st string) {
	s.mu.Lock()
	changed := s.status != st
	s.status = st
	s.mu.Unlock()
	if changed {
		s.m.send("server.status", map[string]any{"serverId": s.id, "status": st}, false)
	}
}

// setStatusIf mengubah status hanya bila status saat ini == from.
func (s *Server) setStatusIf(from, to string) {
	s.mu.Lock()
	ok := s.status == from
	if ok {
		s.status = to
	}
	s.mu.Unlock()
	if ok {
		s.m.send("server.status", map[string]any{"serverId": s.id, "status": to}, false)
	}
}

func (s *Server) setDesired(v bool) {
	s.mu.Lock()
	s.desired = v
	s.mu.Unlock()
	s.persist()
}

func (s *Server) persist() {
	s.mu.Lock()
	p := persisted{Cfg: s.cfg, Desired: s.desired, Installed: s.installed}
	s.mu.Unlock()
	b, err := json.MarshalIndent(p, "", "  ")
	if err != nil {
		return
	}
	path := filepath.Join(s.m.cfgDir(), s.id+".json")
	tmp := path + ".tmp"
	if os.WriteFile(tmp, b, 0o600) == nil {
		_ = os.Rename(tmp, path)
	}
}

func (s *Server) onLine(line string) {
	if s.subscribed.Load() {
		s.m.send("console.line", map[string]any{"serverId": s.id, "line": line}, true)
	}
	s.mu.Lock()
	re := s.doneRe
	st := s.status
	s.mu.Unlock()
	if re != nil && st == "STARTING" && re.MatchString(reANSI.ReplaceAllString(line, "")) {
		s.setStatusIf("STARTING", "RUNNING")
	}
}

func (s *Server) fs() *files.FS {
	cfg := s.config()
	return &files.FS{
		Root:            s.dir,
		Denylist:        cfg.Denylist,
		UID:             s.m.cfg.ContainerUID,
		GID:             s.m.cfg.ContainerGID,
		DiskUsed:        func() int64 { return s.diskBytes.Load() },
		DiskLimit:       cfg.DiskMb * 1024 * 1024,
		ExtractMaxFiles: s.m.cfg.ExtractMaxFiles,
		ExtractMaxBytes: s.m.cfg.ExtractMaxBytes,
	}
}

// ---------- konfigurasi proses native ----------

func convertStartup(s string) string {
	return reTpl.ReplaceAllStringFunc(s, func(m string) string {
		return `"$` + m[2:len(m)-2] + `"`
	})
}

func buildEnv(cfg ServerCfg, workDir string) []string {
	m := map[string]string{}
	for k, v := range cfg.Env {
		m[k] = v
	}
	m["HOME"] = workDir
	m["SERVER_DIR"] = workDir
	m["SERVER_MEMORY"] = strconv.FormatInt(cfg.MemoryMb, 10)
	if cfg.Primary.IP != "" {
		m["SERVER_IP"] = cfg.Primary.IP
	} else {
		m["SERVER_IP"] = "0.0.0.0"
	}
	m["SERVER_PORT"] = strconv.Itoa(cfg.Primary.Port)
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	out := make([]string, 0, len(keys))
	for _, k := range keys {
		out = append(out, k+"="+m[k])
	}
	return runner.MergeHostEnv(out)
}

// cpuQuota mengubah persen CPU menjadi quota (periode 100000 us). 0 = tanpa batas.
func cpuQuota(percent int64) int64 {
	if percent <= 0 {
		return 0
	}
	return percent * 1000
}

// swapLimit menghitung batas memori + swap dalam byte. 0 = tanpa swap, -1 = swap tanpa batas.
func swapLimit(memMb, swapMb int64) int64 {
	if swapMb < 0 {
		return -1
	}
	if memMb == 0 {
		return 0
	}
	return memMb*1024*1024 + swapMb*1024*1024
}

// ---------- siklus hidup ----------

func (s *Server) runProcess() error {
	cfg := s.config()
	if err := os.MkdirAll(s.dir, 0o755); err != nil {
		return err
	}
	if s.m.cfg.ContainerUID > 0 && s.m.cfg.ContainerGID > 0 {
		_ = os.Chown(s.dir, s.m.cfg.ContainerUID, s.m.cfg.ContainerGID)
	}
	proc, err := runner.Start(s.m.ctx, runner.Options{
		Command: convertStartup(cfg.Startup),
		WorkDir: s.dir,
		Env:     buildEnv(cfg, s.dir),
		UID:     s.m.cfg.ContainerUID,
		GID:     s.m.cfg.ContainerGID,
	})
	if err != nil {
		return err
	}
	s.watch(proc)
	return nil
}

// watch memulai pembaca keluaran dan pemantau statistik untuk proses native yang berjalan.
func (s *Server) watch(proc *runner.Process) {
	ch := make(chan struct{})
	sctx, cancel := context.WithCancel(s.m.ctx)
	s.mu.Lock()
	s.proc = proc
	s.exited = ch
	s.cancelStats = cancel
	s.mu.Unlock()
	s.con.SetStdin(proc.Stdin())
	go func() {
		buf := make([]byte, 8192)
		out := proc.Output()
		for {
			n, err := out.Read(buf)
			if n > 0 {
				s.con.Feed(buf[:n])
			}
			if err != nil {
				break
			}
		}
		code, _ := proc.Wait()
		s.con.SetStdin(nil)
		s.onExit(code)
	}()
	go s.statsLoop(sctx, proc.PID())
}

func (s *Server) onExit(code int) {
	if s.m.ctx.Err() != nil {
		return
	}
	s.con.Info(fmt.Sprintf("Server berhenti (exit code %d)", code))
	s.mu.Lock()
	if s.cancelStats != nil {
		s.cancelStats()
		s.cancelStats = nil
	}
	s.proc = nil
	ch := s.exited
	s.exited = nil
	s.mu.Unlock()
	if ch != nil {
		close(ch)
	}
	s.setDesired(false)
	s.setStatus("OFFLINE")
}

func (s *Server) startLocked() {
	switch s.getStatus() {
	case "RUNNING", "STARTING", "STOPPING":
		return
	}
	s.setStatus("STARTING")
	s.setDesired(true)
	if err := s.runProcess(); err != nil {
		s.con.Info("Gagal menjalankan server: " + err.Error())
		s.setDesired(false)
		s.setStatus("OFFLINE")
		return
	}
	if s.config().DoneRegex == "" {
		s.setStatusIf("STARTING", "RUNNING")
	}
}

func (s *Server) stopLocked() {
	s.mu.Lock()
	ch := s.exited
	proc := s.proc
	s.mu.Unlock()
	if ch == nil || proc == nil {
		if s.getStatus() != "OFFLINE" && s.getStatus() != "INSTALL_FAILED" {
			s.setStatus("OFFLINE")
		}
		return
	}
	s.setStatus("STOPPING")
	s.setDesired(false)
	cfg := s.config()
	if cfg.StopType == "COMMAND" {
		if err := s.con.WriteLine(cfg.StopValue); err != nil {
			_ = proc.Signal("SIGTERM")
		}
	} else {
		sig := cfg.StopValue
		if !reSignal.MatchString(sig) {
			sig = "SIGTERM"
		}
		_ = proc.Signal(sig)
	}
	select {
	case <-ch:
		return
	case <-time.After(30 * time.Second):
	}
	s.con.Info("Server tidak berhenti dalam 30 detik, dipaksa mati (SIGKILL)")
	s.killLocked()
}

func (s *Server) killLocked() {
	s.mu.Lock()
	ch := s.exited
	proc := s.proc
	s.mu.Unlock()
	if ch == nil || proc == nil {
		return
	}
	_ = proc.Signal("SIGKILL")
	select {
	case <-ch:
	case <-time.After(10 * time.Second):
	}
}

// Power menjalankan aksi start/stop/restart/kill di latar belakang.
func (s *Server) Power(action string) error {
	switch action {
	case "start", "stop", "restart", "kill":
	default:
		return errors.New("aksi tidak dikenal")
	}
	if !s.opMu.TryLock() {
		return errors.New("server sedang memproses perintah lain")
	}
	if st := s.getStatus(); st == "INSTALLING" {
		s.opMu.Unlock()
		return errors.New("server masih dalam proses instalasi")
	}
	go func() {
		defer s.opMu.Unlock()
		switch action {
		case "start":
			s.startLocked()
		case "stop":
			s.stopLocked()
		case "restart":
			s.stopLocked()
			s.startLocked()
		case "kill":
			s.killLocked()
		}
	}()
	return nil
}

// Command mengirim perintah ke console server.
func (s *Server) Command(text string) error {
	if len(text) == 0 || len(text) > 4096 || strings.ContainsAny(text, "\r\n\x00") {
		return errors.New("perintah tidak valid")
	}
	st := s.getStatus()
	if st != "RUNNING" && st != "STARTING" {
		return errors.New("server tidak sedang berjalan")
	}
	return s.con.WriteLine(text)
}

// ---------- instalasi ----------

func (s *Server) install() {
	s.opMu.Lock()
	defer s.opMu.Unlock()
	cfg := s.config()
	s.setStatus("INSTALLING")
	ok := s.doInstall(cfg)
	if ok {
		s.mu.Lock()
		s.installed = true
		s.mu.Unlock()
		s.persist()
		s.setStatus("OFFLINE")
	} else {
		s.setStatus("INSTALL_FAILED")
	}
	s.m.send("install.done", map[string]any{"serverId": s.id, "ok": ok}, false)
}

func (s *Server) doInstall(cfg ServerCfg) bool {
	ctx, cancel := context.WithTimeout(s.m.ctx, 20*time.Minute)
	defer cancel()
	uid, gid := s.m.cfg.ContainerUID, s.m.cfg.ContainerGID
	if err := os.MkdirAll(s.dir, 0o755); err != nil {
		s.con.Info("gagal membuat direktori: " + err.Error())
		return false
	}
	if uid > 0 && gid > 0 {
		_ = os.Chown(s.dir, uid, gid)
	}
	if strings.TrimSpace(cfg.InstallScript) == "" {
		return true
	}
	s.con.Info("Memulai instalasi native ...")
	proc, err := runner.Start(ctx, runner.Options{
		Command: cfg.InstallScript,
		WorkDir: s.dir,
		Env:     buildEnv(cfg, s.dir),
		UID:     uid,
		GID:     gid,
	})
	if err != nil {
		s.con.Info("gagal memulai instalasi: " + err.Error())
		return false
	}
	readDone := make(chan struct{})
	go func() {
		defer close(readDone)
		buf := make([]byte, 8192)
		out := proc.Output()
		for {
			n, err := out.Read(buf)
			if n > 0 {
				s.con.Feed(buf[:n])
			}
			if err != nil {
				return
			}
		}
	}()
	code, err := proc.Wait()
	select {
	case <-readDone:
	case <-time.After(5 * time.Second):
	}
	if uid > 0 && gid > 0 {
		files.ChownTree(s.dir, uid, gid)
	}
	if err != nil && code != 0 {
		s.con.Info(fmt.Sprintf("instalasi gagal (exit code %d): %v", code, err))
		return false
	}
	if code != 0 {
		s.con.Info(fmt.Sprintf("instalasi gagal (exit code %d)", code))
		return false
	}
	s.con.Info("Instalasi selesai.")
	return true
}

// ---------- statistik native (/proc) ----------

func (s *Server) statsLoop(ctx context.Context, pgid int) {
	prev := runner.SampleGroup(pgid)
	var lastSent time.Time
	hostMem := runner.HostMemBytes()
	t := time.NewTicker(2 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-t.C:
			cur := runner.SampleGroup(pgid)
			cpu := runner.CPUPercent(prev, cur)
			prev = cur

			cfg := s.config()
			memLimit := uint64(cfg.MemoryMb) * 1024 * 1024
			if memLimit == 0 {
				memLimit = hostMem
			}
			interval := 15 * time.Second
			if s.subscribed.Load() {
				interval = 2 * time.Second
			}
			if time.Since(lastSent) >= interval {
				lastSent = time.Now()
				s.m.send("stats", map[string]any{
					"serverId":  s.id,
					"cpu":       cpu,
					"memBytes":  cur.MemBytes,
					"memLimit":  memLimit,
					"netRx":     uint64(0),
					"netTx":     uint64(0),
					"diskBytes": s.diskBytes.Load(),
				}, true)
			}
		}
	}
}
