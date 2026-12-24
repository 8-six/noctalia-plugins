package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net"
	"os"
	"path/filepath"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"
	"golang.org/x/sys/unix"
)

const (
	commandTimeout   = 30 * time.Second
	lockTimeout      = 5 * time.Second
	lockInterval     = 100 * time.Millisecond
	readerInterval   = 5 * time.Second
	longestCommand   = 4096
	privateFileMode  = 0o600
	othersPermission = 0o177
)

var (
	errRunning        = errors.New("another headphonesd is running")
	errUnknownCommand = errors.New("unknown command")
)

// command is what the panel asks for.
type command struct {
	Address string          `json:"address"`
	Action  string          `json:"do"`
	Key     string          `json:"key,omitempty"`
	Value   json.RawMessage `json:"value,omitempty"`
}

type answer struct {
	IsDone  bool   `json:"ok"`
	Problem string `json:"error,omitempty"`
}

// daemon follows the paired headphones, writes them as lines of JSON, and obeys commands.
type daemon struct {
	client  *bluez
	output  io.Writer
	changed chan struct{}
	running sync.WaitGroup

	mutex   sync.Mutex
	keepers map[dbus.ObjectPath]*activeKeeper
}

type activeKeeper struct {
	*keeper

	stop context.CancelFunc
}

func socketPath() string {
	directory := os.Getenv("XDG_RUNTIME_DIR")
	if directory == "" {
		directory = fmt.Sprintf("/run/user/%d", os.Getuid())
	}

	return filepath.Join(directory, "noctalia-headphones.sock")
}

// runDaemon serves until the context ends, or until nobody reads the output.
func runDaemon(ctx context.Context, output *os.File) error {
	lock, err := lockDaemon(ctx, socketPath()+".lock")
	if err != nil {
		return err
	}
	defer lock.Close()

	client, err := openBluez(ctx)
	if err != nil {
		return err
	}
	defer client.close()

	listener, err := listen(ctx, socketPath())
	if err != nil {
		return err
	}
	defer listener.Close() //nolint:errcheck // Nothing is left to do with it.

	ctx, cancel := context.WithCancel(ctx)

	served := &daemon{
		client:  client,
		output:  output,
		changed: make(chan struct{}, 1),
		keepers: map[dbus.ObjectPath]*activeKeeper{},
	}

	defer served.running.Wait()
	defer cancel()

	go served.serve(ctx, listener)
	go watchReader(ctx, output, cancel)

	return served.follow(ctx)
}

// lockDaemon waits for the daemon of an earlier load of the plugin to end.
func lockDaemon(ctx context.Context, path string) (*os.File, error) {
	file, err := os.OpenFile(path, os.O_CREATE|os.O_RDWR, privateFileMode) //nolint:gosec // The user's own directory.
	if err != nil {
		return nil, fmt.Errorf("open the lock: %w", err)
	}

	ctx, cancel := context.WithTimeout(ctx, lockTimeout)
	defer cancel()

	for {
		err = unix.Flock(int(file.Fd()), unix.LOCK_EX|unix.LOCK_NB)
		if err == nil {
			return file, nil
		}

		select {
		case <-ctx.Done():
			_ = file.Close() // The error that matters is the lock.

			return nil, errRunning
		case <-time.After(lockInterval):
		}
	}
}

func listen(ctx context.Context, path string) (net.Listener, error) {
	// The lock says that nobody uses it.
	err := os.Remove(path)
	if err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, fmt.Errorf("remove the old socket: %w", err)
	}

	previous := unix.Umask(othersPermission)
	defer unix.Umask(previous)

	var configuration net.ListenConfig

	listener, err := configuration.Listen(ctx, "unix", path)
	if err != nil {
		return nil, fmt.Errorf("listen for commands: %w", err)
	}

	return listener, nil
}

// watchReader stops the daemon when Noctalia is gone, which nothing else would tell while there is nothing to write.
func watchReader(ctx context.Context, output *os.File, stop context.CancelFunc) {
	ticker := time.NewTicker(readerInterval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			reader := []unix.PollFd{{Fd: int32(output.Fd())}}

			ready, err := unix.Poll(reader, 0)
			if err == nil && ready > 0 {
				stop()

				return
			}
		}
	}
}

func (daemon *daemon) follow(ctx context.Context) error {
	var last []byte

	for {
		changes := daemon.client.changes()
		daemon.syncKeepers(ctx)

		line, err := json.Marshal(map[string][]description{"headphones": daemon.describe()})
		if err != nil {
			return fmt.Errorf("describe the headphones: %w", err)
		}

		if !bytes.Equal(line, last) {
			_, err = daemon.output.Write(append(bytes.Clone(line), '\n'))
			if errors.Is(err, unix.EPIPE) {
				return nil
			}

			if err != nil {
				return fmt.Errorf("write the headphones: %w", err)
			}

			last = line
		}

		select {
		case <-ctx.Done():
			return nil
		case <-changes:
		case <-daemon.changed:
		}
	}
}

func (daemon *daemon) announce() {
	select {
	case daemon.changed <- struct{}{}:
	default:
	}
}

// syncKeepers has one keeper for each pair of known headphones that is paired.
func (daemon *daemon) syncKeepers(ctx context.Context) {
	daemon.mutex.Lock()
	defer daemon.mutex.Unlock()

	for path, active := range daemon.keepers {
		if !property[bool](active.device(), "Paired") {
			active.stop()
			delete(daemon.keepers, path)

			continue
		}

		active.notice()
	}

	for _, path := range daemon.client.pathsWith(deviceInterface) {
		device := daemon.client.get(path, deviceInterface)
		known, isKnown := findModel(property[string](device, "Name"))

		if daemon.keepers[path] != nil || !isKnown || !property[bool](device, "Paired") {
			continue
		}

		keeperContext, stop := context.WithCancel(ctx)
		active := &activeKeeper{keeper: newKeeper(daemon.client, path, known, daemon.announce), stop: stop}
		daemon.keepers[path] = active

		daemon.running.Go(func() {
			defer stop()

			active.run(keeperContext)
		})
	}
}

func (daemon *daemon) describe() []description {
	daemon.mutex.Lock()
	defer daemon.mutex.Unlock()

	described := []description{}

	for _, path := range daemon.client.pathsWith(deviceInterface) {
		if active := daemon.keepers[path]; active != nil {
			described = append(described, active.describe())
		}
	}

	return described
}

func (daemon *daemon) serve(ctx context.Context, listener net.Listener) {
	for {
		connection, err := listener.Accept()
		if err != nil {
			return
		}

		go daemon.answer(ctx, connection)
	}
}

func (daemon *daemon) answer(ctx context.Context, connection net.Conn) {
	defer connection.Close() //nolint:errcheck // The client has its answer, or left.

	ctx, cancel := context.WithTimeout(ctx, commandTimeout)
	defer cancel()

	_ = connection.SetDeadline(time.Now().Add(commandTimeout)) // It fails only when closed, as the next read does.

	var requested command

	result := answer{IsDone: true}

	line, err := bufio.NewReader(io.LimitReader(connection, longestCommand)).ReadBytes('\n')
	if err == nil {
		err = json.Unmarshal(line, &requested)
	}

	if err == nil {
		err = daemon.obey(ctx, requested)
	}

	if err != nil {
		slog.InfoContext(ctx, "refused", "command", requested.Key, "error", err)

		result = answer{Problem: err.Error()}
	}

	encoded, _ := json.Marshal(result)             //nolint:errchkjson // A bool and a string always encode.
	_, _ = connection.Write(append(encoded, '\n')) // A client that left does not need it.
}

func (daemon *daemon) obey(ctx context.Context, requested command) error {
	active := daemon.find(requested.Address)
	if active == nil {
		return fmt.Errorf("%w: headphones %q", errNotFound, requested.Address)
	}

	switch requested.Action {
	case "release":
		active.release()
	case "resume":
		active.resume()
	case "set":
		return active.apply(ctx, requested.Key, requested.Value)
	default:
		return fmt.Errorf("%w: %q", errUnknownCommand, requested.Action)
	}

	return nil
}

func (daemon *daemon) find(address string) *keeper {
	daemon.mutex.Lock()
	defer daemon.mutex.Unlock()

	for _, active := range daemon.keepers {
		if property[string](active.device(), "Address") == address {
			return active.keeper
		}
	}

	return nil
}
