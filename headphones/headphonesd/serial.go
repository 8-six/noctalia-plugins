package main

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"slices"
	"sync"
	"time"

	"golang.org/x/sys/unix"
)

const (
	serialTimeout    = 8 * time.Second
	serialBufferSize = 1024
	incomingSize     = 16

	// Pieces without a pause between them crashed a QCY H3 Pro.
	piecePause = 60 * time.Millisecond
)

// serialPort carries the bytes of a protocol, over RFCOMM or over two characteristics.
type serialPort interface {
	write(ctx context.Context, data []byte) error
	incoming() <-chan []byte
	done() <-chan struct{}
	close()
}

// radioPort is a serial port over RFCOMM, on the connection that already carries the audio.
type radioPort struct {
	file     *os.File
	received chan []byte
	closed   chan struct{}
	closing  sync.Once
}

func openRadioPort(ctx context.Context, address string, channel uint8) (*radioPort, error) {
	hardware, err := net.ParseMAC(address)
	if err != nil {
		return nil, fmt.Errorf("parse the address: %w", err)
	}

	// The kernel wants the address from its last byte to its first.
	slices.Reverse(hardware)

	descriptor, err := unix.Socket(
		unix.AF_BLUETOOTH, unix.SOCK_STREAM|unix.SOCK_NONBLOCK|unix.SOCK_CLOEXEC, unix.BTPROTO_RFCOMM)
	if err != nil {
		return nil, fmt.Errorf("open a serial port: %w", err)
	}

	err = unix.Connect(descriptor, &unix.SockaddrRFCOMM{Addr: [6]byte(hardware), Channel: channel})
	if err != nil && !errors.Is(err, unix.EINPROGRESS) {
		_ = unix.Close(descriptor) // The error that matters is the first.

		return nil, fmt.Errorf("connect the serial port: %w", err)
	}

	port := &radioPort{
		file:     os.NewFile(uintptr(descriptor), "rfcomm"),
		received: make(chan []byte, incomingSize),
		closed:   make(chan struct{}),
	}

	err = port.waitConnected(ctx)
	if err != nil {
		port.close()

		return nil, fmt.Errorf("connect the serial port: %w", err)
	}

	go port.read()

	return port, nil
}

func (port *radioPort) waitConnected(ctx context.Context) error {
	err := port.file.SetWriteDeadline(time.Now().Add(serialTimeout))
	if err != nil {
		return fmt.Errorf("limit the wait: %w", err)
	}

	stop := context.AfterFunc(ctx, port.close)
	defer stop()

	connection, err := port.file.SyscallConn()
	if err != nil {
		return fmt.Errorf("reach the socket: %w", err)
	}

	var failure error

	err = connection.Write(func(descriptor uintptr) bool {
		waiting := []unix.PollFd{{Fd: int32(descriptor), Events: unix.POLLOUT}} //nolint:gosec // A descriptor is small.

		ready, pollError := unix.Poll(waiting, 0)
		if pollError != nil || ready == 0 {
			return false
		}

		code, optionError := unix.GetsockoptInt(int(descriptor), unix.SOL_SOCKET, unix.SO_ERROR)
		if optionError == nil && code != 0 {
			optionError = unix.Errno(code)
		}

		failure = optionError

		return true
	})

	return errors.Join(err, failure, port.file.SetWriteDeadline(time.Time{}))
}

func (port *radioPort) read() {
	defer port.close()

	buffer := make([]byte, serialBufferSize)

	for {
		size, err := port.file.Read(buffer)
		if err != nil {
			return
		}

		select {
		case <-port.closed:
			return
		case port.received <- bytes.Clone(buffer[:size]):
		}
	}
}

func (port *radioPort) write(_ context.Context, data []byte) error {
	err := port.file.SetWriteDeadline(time.Now().Add(serialTimeout))
	if err != nil {
		return errClosed
	}

	_, err = port.file.Write(data)
	if err != nil {
		return fmt.Errorf("write to the serial port: %w", err)
	}

	return nil
}

func (port *radioPort) incoming() <-chan []byte {
	return port.received
}

func (port *radioPort) done() <-chan struct{} {
	return port.closed
}

func (port *radioPort) close() {
	port.closing.Do(func() {
		close(port.closed)

		_ = port.file.Close() // Nothing is left to do with it.
	})
}

// gattPort is a serial port over two characteristics, one to write and one that announces.
type gattPort struct {
	*gattLink

	writer   uint16
	received chan []byte
}

func openGATTPort(ctx context.Context, link *gattLink, writer, notifier uint16) (*gattPort, error) {
	port := &gattPort{gattLink: link, writer: writer, received: make(chan []byte, incomingSize)}

	err := link.notify(ctx, notifier, func(value []byte) {
		select {
		case <-link.closed:
		case port.received <- value:
		}
	})
	if err != nil {
		return nil, err
	}

	return port, nil
}

func (port *gattPort) write(ctx context.Context, data []byte) error {
	isFirst := true

	for piece := range slices.Chunk(data, port.writeSize(port.writer)) {
		if !isFirst {
			time.Sleep(piecePause)
		}

		isFirst = false

		err := port.gattLink.write(ctx, port.writer, piece)
		if err != nil {
			return err
		}
	}

	return nil
}

func (port *gattPort) incoming() <-chan []byte {
	return port.received
}
