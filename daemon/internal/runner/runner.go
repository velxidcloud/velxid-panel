// Paket runner: menjalankan proses server dan skrip instalasi secara native di Linux (tanpa Docker).
package runner

import (
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
)

// Options parameter untuk menjalankan proses native.
type Options struct {
	Command string
	WorkDir string
	Env     []string
	UID     int
	GID     int
}

// Process membungkus proses OS native beserta process group-nya.
type Process struct {
	cmd    *exec.Cmd
	stdin  io.WriteCloser
	outR   *io.PipeReader
	outW   *io.PipeWriter
	done   chan struct{}
	mu     sync.Mutex
	pid    int
	exited bool
	code   int
	err    error
}

var (
	reApkLine = regexp.MustCompile(`(?m)^[ \t]*apk[ \t]+add[^\n]*$`)
)

// NormalizeScript menyesuaikan skrip/startup bergaya Docker (/mnt/server, /home/container, apk add)
// agar berjalan mulus secara native di host Linux.
func NormalizeScript(script, workDir string) string {
	s := strings.ReplaceAll(script, "/mnt/server", workDir)
	s = strings.ReplaceAll(s, "/home/container", workDir)
	s = reApkLine.ReplaceAllString(s, "true # (mode native: paket sistem memakai runtime host)")
	return s
}

// Start menjalankan perintah di /bin/sh -c dalam process group tersendiri.
func Start(ctx context.Context, opts Options) (*Process, error) {
	if err := os.MkdirAll(opts.WorkDir, 0o755); err != nil {
		return nil, err
	}
	script := NormalizeScript(opts.Command, opts.WorkDir)
	cmd := exec.CommandContext(ctx, "/bin/sh", "-c", script)
	cmd.Dir = opts.WorkDir
	cmd.Env = opts.Env
	attr := &syscall.SysProcAttr{Setpgid: true}
	if os.Geteuid() == 0 && opts.UID > 0 && opts.GID > 0 {
		attr.Credential = &syscall.Credential{
			Uid: uint32(opts.UID),
			Gid: uint32(opts.GID),
		}
	}
	cmd.SysProcAttr = attr

	stdin, err := cmd.StdinPipe()
	if err != nil {
		return nil, err
	}
	outR, outW := io.Pipe()
	cmd.Stdout = outW
	cmd.Stderr = outW

	if err := cmd.Start(); err != nil {
		_ = stdin.Close()
		_ = outW.Close()
		_ = outR.Close()
		return nil, err
	}

	p := &Process{
		cmd:   cmd,
		stdin: stdin,
		outR:  outR,
		outW:  outW,
		done:  make(chan struct{}),
		pid:   cmd.Process.Pid,
	}

	go func() {
		err := cmd.Wait()
		code := 0
		if err != nil {
			var ee *exec.ExitError
			if errors.As(err, &ee) {
				code = ee.ExitCode()
			} else {
				code = -1
			}
		}
		p.mu.Lock()
		p.exited = true
		p.code = code
		p.err = err
		p.mu.Unlock()
		_ = outW.Close()
		_ = stdin.Close()
		close(p.done)
	}()

	return p, nil
}

// Stdin mengembalikan writer stdin proses.
func (p *Process) Stdin() io.WriteCloser { return p.stdin }

// Output mengembalikan reader gabungan stdout+stderr.
func (p *Process) Output() io.Reader { return p.outR }

// PID mengembalikan PID/PGID proses utama.
func (p *Process) PID() int { return p.pid }

// Done channel yang ditutup saat proses berhenti.
func (p *Process) Done() <-chan struct{} { return p.done }

// Wait menunggu proses selesai dan mengembalikan exit code.
func (p *Process) Wait() (int, error) {
	<-p.done
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.code, p.err
}

// Signal mengirim sinyal POSIX ke seluruh process group (-pgid).
func (p *Process) Signal(name string) error {
	p.mu.Lock()
	if p.exited || p.pid <= 0 {
		p.mu.Unlock()
		return nil
	}
	pid := p.pid
	p.mu.Unlock()
	sig := parseSignal(name)
	err := syscall.Kill(-pid, sig)
	if errors.Is(err, syscall.ESRCH) {
		return nil
	}
	return err
}

func parseSignal(name string) syscall.Signal {
	switch strings.ToUpper(strings.TrimSpace(name)) {
	case "SIGINT", "INT":
		return syscall.SIGINT
	case "SIGKILL", "KILL":
		return syscall.SIGKILL
	case "SIGHUP", "HUP":
		return syscall.SIGHUP
	case "SIGQUIT", "QUIT":
		return syscall.SIGQUIT
	default:
		return syscall.SIGTERM
	}
}

// ProcSample snapshot CPU ticks dan RSS memori (bytes) untuk satu process group.
type ProcSample struct {
	CPUTicks uint64
	MemBytes uint64
	At       time.Time
}

// SampleGroup mengumpulkan total CPU ticks dan VmRSS dari semua proses dalam process group pgid.
func SampleGroup(pgid int) ProcSample {
	s := ProcSample{At: time.Now()}
	if pgid <= 0 {
		return s
	}
	entries, err := os.ReadDir("/proc")
	if err != nil {
		return s
	}
	for _, e := range entries {
		if !e.IsDir() {
			continue
		}
		pid, err := strconv.Atoi(e.Name())
		if err != nil {
			continue
		}
		pgrp, ticks, ok := readStat(pid)
		if !ok || pgrp != pgid {
			continue
		}
		s.CPUTicks += ticks
		s.MemBytes += readRSS(pid)
	}
	return s
}

func readStat(pid int) (pgrp int, ticks uint64, ok bool) {
	b, err := os.ReadFile(filepath.Join("/proc", strconv.Itoa(pid), "stat"))
	if err != nil {
		return 0, 0, false
	}
	raw := string(b)
	rp := strings.LastIndexByte(raw, ')')
	if rp < 0 || rp+2 >= len(raw) {
		return 0, 0, false
	}
	fields := strings.Fields(raw[rp+2:])
	// fields[0]=state, [1]=ppid, [2]=pgrp, [11]=utime, [12]=stime
	if len(fields) < 13 {
		return 0, 0, false
	}
	pg, err := strconv.Atoi(fields[2])
	if err != nil {
		return 0, 0, false
	}
	utime, _ := strconv.ParseUint(fields[11], 10, 64)
	stime, _ := strconv.ParseUint(fields[12], 10, 64)
	return pg, utime + stime, true
}

func readRSS(pid int) uint64 {
	b, err := os.ReadFile(filepath.Join("/proc", strconv.Itoa(pid), "status"))
	if err != nil {
		return 0
	}
	for _, line := range strings.Split(string(b), "\n") {
		if strings.HasPrefix(line, "VmRSS:") {
			parts := strings.Fields(line)
			if len(parts) >= 2 {
				kb, err := strconv.ParseUint(parts[1], 10, 64)
				if err == nil {
					return kb * 1024
				}
			}
			break
		}
	}
	return 0
}

// CPUPercent menghitung persentase CPU dari dua sample (asumsi USER_HZ = 100 di Linux).
func CPUPercent(prev, cur ProcSample) float64 {
	dt := cur.At.Sub(prev.At).Seconds()
	if dt <= 0 || cur.CPUTicks < prev.CPUTicks {
		return 0
	}
	deltaSec := float64(cur.CPUTicks-prev.CPUTicks) / 100.0
	pct := (deltaSec / dt) * 100.0
	if pct < 0 {
		return 0
	}
	return pct
}

// HostMemBytes membaca total RAM host dari /proc/meminfo (untuk batas fallback saat memMb == 0).
func HostMemBytes() uint64 {
	b, err := os.ReadFile("/proc/meminfo")
	if err != nil {
		return 0
	}
	for _, line := range strings.Split(string(b), "\n") {
		if strings.HasPrefix(line, "MemTotal:") {
			parts := strings.Fields(line)
			if len(parts) >= 2 {
				kb, err := strconv.ParseUint(parts[1], 10, 64)
				if err == nil {
					return kb * 1024
				}
			}
			break
		}
	}
	return 0
}

// MergeHostEnv menggabungkan PATH host dengan variabel environment server.
func MergeHostEnv(serverEnv []string) []string {
	hasPath := false
	for _, kv := range serverEnv {
		if strings.HasPrefix(kv, "PATH=") {
			hasPath = true
			break
		}
	}
	if !hasPath {
		p := os.Getenv("PATH")
		if p == "" {
			p = "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
		}
		serverEnv = append(serverEnv, fmt.Sprintf("PATH=%s", p))
	}
	return serverEnv
}
