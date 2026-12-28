//go:build !windows

package main

func AcquireSingleInstance(_ bool) (uintptr, bool) {
	return 0, true
}

func ReleaseSingleInstance(_ uintptr) {}
