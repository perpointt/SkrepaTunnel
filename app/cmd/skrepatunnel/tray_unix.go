//go:build !windows

package main

import (
	"os"
	"path/filepath"
	"syscall"
	"time"
)

func AcquireSingleInstance(dataDir string, waitForRelease bool) (*os.File, bool) {
	if dataDir == "" {
		dataDir = ResolvePaths("").DataDir
	}
	_ = os.MkdirAll(dataDir, 0o700)
	lockPath := filepath.Join(dataDir, "skrepatunnel.lock")

	f, err := os.OpenFile(lockPath, os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return nil, true
	}

	attempts := 1
	if waitForRelease {
		attempts = 30
	}
	for i := 0; i < attempts; i++ {
		if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err == nil {
			return f, true
		}
		if waitForRelease {
			time.Sleep(150 * time.Millisecond)
		}
	}

	_ = f.Close()
	notifyExistingInstance(dataDir)
	return nil, false
}

func ReleaseSingleInstance(f *os.File) {
	if f != nil {
		_ = syscall.Flock(int(f.Fd()), syscall.LOCK_UN)
		_ = f.Close()
	}
}
