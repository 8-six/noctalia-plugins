package main

import (
	"errors"
	"os"
	"testing"
	"time"

	"golang.org/x/sys/unix"
)

// socketPort returns a port over a pair of sockets, which the kernel treats like RFCOMM, and its other end.
func socketPort(t *testing.T) (*radioPort, *os.File) {
	t.Helper()

	ends, err := unix.Socketpair(unix.AF_UNIX, unix.SOCK_STREAM|unix.SOCK_NONBLOCK|unix.SOCK_CLOEXEC, 0)
	if err != nil {
		t.Fatal(err)
	}

	port := &radioPort{
		file:     os.NewFile(uintptr(ends[0]), "port"),
		received: make(chan []byte, incomingSize),
		closed:   make(chan struct{}),
	}
	other := os.NewFile(uintptr(ends[1]), "headphones")

	t.Cleanup(func() {
		port.close()

		_ = other.Close() // A test may have closed it.
	})

	err = port.waitConnected(t.Context())
	if err != nil {
		t.Fatal(err)
	}

	go port.read()

	return port, other
}

func TestSerialPortCarriesBytesBothWays(t *testing.T) {
	t.Parallel()

	port, other := socketPort(t)

	err := port.write(t.Context(), []byte("ping"))
	if err != nil {
		t.Fatal(err)
	}

	buffer := make([]byte, 16)

	size, err := other.Read(buffer)
	if err != nil || string(buffer[:size]) != "ping" {
		t.Errorf("the headphones got %q, %v", buffer[:size], err)
	}

	_, err = other.WriteString("pong")
	if err != nil {
		t.Fatal(err)
	}

	select {
	case got := <-port.incoming():
		if string(got) != "pong" {
			t.Errorf("got %q, want pong", got)
		}
	case <-time.After(patience):
		t.Error("nothing arrived")
	}
}

func TestSerialPortEndsWithTheHeadphones(t *testing.T) {
	t.Parallel()

	port, other := socketPort(t)

	_ = other.Close() // The port tells.

	select {
	case <-port.done():
	case <-time.After(patience):
		t.Error("the port is still open")
	}

	if err := port.write(t.Context(), []byte("ping")); !errors.Is(err, errClosed) {
		t.Errorf("write() = %v, want %v", err, errClosed)
	}
}
