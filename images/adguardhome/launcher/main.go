// cap-launch raises CAP_NET_BIND_SERVICE as an ambient capability and execs its argument.
//
// AdGuard Home's first-run check (CanBindPrivilegedPorts) only accepts root or an ambient
// CAP_NET_BIND_SERVICE, which a file capability on its own binary never sets. This binary carries
// the file capability (cap_net_bind_service=+eip, set in the Dockerfile) and hands it on.
// If the capability is not available (not in the bounding set, or no-new-privileges) it execs
// anyway: the target then runs unprivileged and ports above 1023 still work.
package main

import (
	"fmt"
	"os"
	"runtime"
	"syscall"
	"unsafe"
)

const (
	capNetBindService = 10
	capVersion3       = 0x20080522
	prCapAmbient      = 47
	prCapAmbientRaise = 2
)

type capHeader struct {
	version uint32
	pid     int32
}

type capData struct{ effective, permitted, inheritable uint32 }

// Capabilities and the ambient set are per thread, so everything happens on the main one.
func init() { runtime.LockOSThread() }

func raise() error {
	h := capHeader{version: capVersion3}
	var d [2]capData
	if _, _, e := syscall.RawSyscall(syscall.SYS_CAPGET, uintptr(unsafe.Pointer(&h)), uintptr(unsafe.Pointer(&d[0])), 0); e != 0 {
		return fmt.Errorf("capget: %w", e)
	}
	d[0].inheritable |= 1 << capNetBindService
	if _, _, e := syscall.RawSyscall(syscall.SYS_CAPSET, uintptr(unsafe.Pointer(&h)), uintptr(unsafe.Pointer(&d[0])), 0); e != 0 {
		return fmt.Errorf("capset: %w", e)
	}
	if _, _, e := syscall.RawSyscall(syscall.SYS_PRCTL, prCapAmbient, prCapAmbientRaise, capNetBindService); e != 0 {
		return fmt.Errorf("ambient raise: %w", e)
	}
	return nil
}

func main() {
	if len(os.Args) < 2 {
		fmt.Fprintln(os.Stderr, "usage: cap-launch <program> [args...]")
		os.Exit(2)
	}
	if err := raise(); err != nil {
		fmt.Fprintf(os.Stderr, "cap-launch: CAP_NET_BIND_SERVICE not granted (%v); ports below 1024 will not work\n", err)
	}
	err := syscall.Exec(os.Args[1], os.Args[1:], os.Environ())
	fmt.Fprintf(os.Stderr, "cap-launch: exec %s: %v\n", os.Args[1], err)
	os.Exit(127)
}
