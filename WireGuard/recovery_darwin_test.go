package main

import (
	"net"
	"os"
	"os/exec"
	"sync"
	"syscall"
	"testing"
	"time"
)

func TestDefunctListenerRecovery(t *testing.T) {
	// Invalidate only this child's sockets, never the test runner's.
	if os.Getenv("SGWG_TEST_DEFUNCT") == "" {
		cmd := exec.Command(os.Args[0], "-test.run=^TestDefunctListenerRecovery$", "-test.timeout=20s")
		cmd.Env = append(os.Environ(), "SGWG_TEST_DEFUNCT=1")
		if output, err := cmd.CombinedOutput(); err != nil {
			t.Fatalf("%v: %s", err, output)
		}
		return
	}
	addr := &syscall.SockaddrInet4{Addr: [4]byte{127, 0, 0, 1}}
	bind := func() (int, error) {
		fd, err := syscall.Socket(syscall.AF_INET, syscall.SOCK_STREAM, 0)
		if err != nil {
			return -1, err
		}
		if err := syscall.Bind(fd, addr); err != nil {
			syscall.Close(fd)
			return -1, err
		}
		return fd, nil
	}
	fd, err := bind()
	if err != nil {
		t.Fatal(err)
	}
	reservation := &reservedSocket{file: os.NewFile(uintptr(fd), "reservation")}
	defer reservation.Close()
	l, err := reservation.listen()
	if err != nil {
		t.Fatal(err)
	}
	addr.Port = l.Addr().(*net.TCPAddr).Port
	busy := make(chan struct{})
	var once sync.Once
	reservation.renew = func() int {
		fd, err := bind()
		if err == syscall.EADDRINUSE {
			once.Do(func() { close(busy) })
		}
		return fd
	}
	events := make(chan int, 8)
	e := &Engine{
		dev: &pauseDevice{}, listener: l, rearm: reservation.listen, isDefunct: reservation.defunct,
		clients: map[net.Conn]struct{}{}, pendingAuth: make(chan struct{}, maxUnauthenticatedClients),
		dialTimeout: time.Minute,
		user: []byte("user"), pass: []byte("pass"), stateChanged: func(state int) { events <- state },
	}
	defer e.Close()
	expect := func(want int) {
		t.Helper()
		select {
		case got := <-events:
			if got != want {
				t.Fatalf("state %d, want %d", got, want)
			}
		case <-time.After(3 * time.Second):
			t.Fatalf("no transition to %d", want)
		}
	}
	dial := func() net.Conn {
		t.Helper()
		c, err := net.DialTimeout("tcp4", l.Addr().String(), time.Second)
		if err != nil {
			t.Fatal(err)
		}
		c.SetDeadline(time.Now().Add(3 * time.Second))
		return c
	}
	authenticate := func(c net.Conn) {
		t.Helper()
		defer c.Close()
		if reply := socksHandshake(t, c, []byte{2}, "user", "pass"); reply[1] != 0 {
			t.Fatal("original credentials rejected")
		}
	}
	queued := dial()
	e.Rebind()
	expect(engineAvailable)
	go e.acceptLoop(l)
	authenticate(queued)
	for _, resume := range []bool{false, true} {
		if resume {
			e.SetPaused(true)
			expect(enginePaused)
		}
		const disconnectAll = 2
		if _, _, err := syscall.Syscall(syscall.SYS_PID_SHUTDOWN_SOCKETS, uintptr(os.Getpid()), disconnectAll, 0); err != 0 {
			t.Fatal(err)
		}
		if !resume {
			blocker, err := bind()
			if err != nil {
				t.Fatal(err)
			}
			e.Rebind()
			expect(engineUnavailable)
			select {
			case <-busy:
			case <-time.After(3 * time.Second):
				t.Fatal("did not try to reclaim the published port")
			}
			syscall.Close(blocker)
		} else {
			e.SetPaused(false)
			expect(engineUnavailable)
		}
		expect(engineAvailable)
		authenticate(dial())
	}
}
