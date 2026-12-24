package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"golang.org/x/sys/unix"
)

const (
	// runAsProgram makes the test binary be headphonesd.
	runAsProgram = "HEADPHONESD_TEST_PROGRAM"
	// A computer with Bluetooth first looks for the serial port of the fake, for up to 8 s.
	patience = 30 * time.Second
)

func TestMain(m *testing.M) {
	if os.Getenv(runAsProgram) != "" {
		main()

		return
	}

	// The tests mostly wait for the daemon.
	_ = flag.Set("test.parallel", "16") // The testing package always has it.

	m.Run()
}

// testDaemon is a headphonesd of its own, on the bus of a fake BlueZ.
type testDaemon struct {
	t       *testing.T
	bluez   *fakeBluez
	runtime string
	command *exec.Cmd
	output  io.ReadCloser
	lines   chan []description
	log     bytes.Buffer
	last    []description
}

// startDaemon starts headphonesd and waits until it lists the headphones, which are away.
func startDaemon(t *testing.T, headphones fakeHeadphones) *testDaemon {
	t.Helper()
	t.Parallel()

	daemon := &testDaemon{t: t, bluez: startBluez(t, headphones), runtime: t.TempDir(), lines: make(chan []description)}
	daemon.start()

	if first := daemon.await(func(description) bool { return true }); first.Status != statusAway {
		t.Fatalf("status = %q, want %q", first.Status, statusAway)
	}

	return daemon
}

func (daemon *testDaemon) program(args ...string) *exec.Cmd {
	program := exec.CommandContext(daemon.t.Context(), os.Args[0], args...)
	program.Env = append(os.Environ(),
		runAsProgram+"=1",
		"DBUS_SYSTEM_BUS_ADDRESS="+daemon.bluez.busAddress,
		"XDG_RUNTIME_DIR="+daemon.runtime,
	)

	return program
}

func (daemon *testDaemon) start() {
	daemon.t.Helper()

	daemon.command = daemon.program("run")
	daemon.command.Stderr = &daemon.log

	output, err := daemon.command.StdoutPipe()
	if err != nil {
		daemon.t.Fatal(err)
	}

	daemon.output = output

	err = daemon.command.Start()
	if err != nil {
		daemon.t.Fatal(err)
	}

	daemon.t.Cleanup(func() {
		if daemon.command.ProcessState == nil {
			_ = daemon.stop() // The end of the test kills it, and other tests look at how it ends.
		}

		if bytes.Contains(daemon.log.Bytes(), []byte("DATA RACE")) {
			daemon.t.Errorf("headphonesd has a race:\n%s", &daemon.log)
		}
	})

	go daemon.read(output)
}

func (daemon *testDaemon) read(output io.Reader) {
	defer close(daemon.lines)

	scanner := bufio.NewScanner(output)

	for scanner.Scan() {
		var line struct {
			Headphones []description `json:"headphones"`
		}

		err := json.Unmarshal(scanner.Bytes(), &line)
		if err != nil {
			daemon.t.Errorf("headphonesd wrote %q: %v", scanner.Text(), err)
		}

		daemon.lines <- line.Headphones
	}
}

// awaitList reads what the daemon writes until the list of headphones is as wanted.
func (daemon *testDaemon) awaitList(isWanted func(list []description) bool) {
	daemon.t.Helper()

	timeout := time.After(patience)

	for !isWanted(daemon.last) {
		select {
		case list, isOpen := <-daemon.lines:
			if !isOpen {
				daemon.t.Fatalf("headphonesd ended:\n%s", &daemon.log)
			}

			daemon.last = list
		case <-timeout:
			daemon.t.Fatalf("headphonesd did not get there: %+v", daemon.last)
		}
	}
}

func (daemon *testDaemon) await(isWanted func(known description) bool) description {
	daemon.t.Helper()
	daemon.awaitList(func(list []description) bool { return len(list) == 1 && isWanted(list[0]) })

	return daemon.last[0]
}

func (daemon *testDaemon) awaitStatus(status string) description {
	daemon.t.Helper()

	return daemon.await(func(known description) bool { return known.Status == status })
}

// connect turns the headphones on and waits for their controls.
func (daemon *testDaemon) connect() description {
	daemon.t.Helper()
	daemon.bluez.call()

	return daemon.awaitStatus(statusReady)
}

var errSend = errors.New("send failed")

// ask runs `headphonesd send`, while it goes on reading what the daemon writes.
func (daemon *testDaemon) ask(requested command) error {
	daemon.t.Helper()

	requested.Address = fakeAddress

	encoded, err := json.Marshal(requested)
	if err != nil {
		daemon.t.Fatal(err)
	}

	done := make(chan error, 1)

	go func() {
		output, runError := daemon.program("send", string(encoded)).CombinedOutput()
		if runError != nil {
			runError = fmt.Errorf("%w: %s", errSend, output)
		}

		done <- runError
	}()

	for {
		select {
		case err = <-done:
			return err
		case list := <-daemon.lines:
			daemon.last = list
		}
	}
}

func (daemon *testDaemon) set(key, value string) error {
	daemon.t.Helper()

	return daemon.ask(command{Action: "set", Key: key, Value: json.RawMessage(value)})
}

func (daemon *testDaemon) mustSet(key, value string) {
	daemon.t.Helper()

	err := daemon.set(key, value)
	if err != nil {
		daemon.t.Fatalf("set %s to %s: %v", key, value, err)
	}
}

// stop ends the daemon as Noctalia does, and returns how it ended.
func (daemon *testDaemon) stop() error {
	_ = daemon.command.Process.Signal(unix.SIGTERM) // It may have ended.

	return daemon.wait()
}

func (daemon *testDaemon) wait() error {
	for range daemon.lines {
		continue // What it still writes would block it.
	}

	return daemon.command.Wait() //nolint:wrapcheck // The tests look at the exit code.
}

func TestSendExplainsThatNoDaemonRuns(t *testing.T) {
	t.Parallel()

	program := exec.CommandContext(t.Context(), os.Args[0], "send", "{}")
	program.Env = append(os.Environ(), runAsProgram+"=1", "XDG_RUNTIME_DIR="+t.TempDir())

	output, err := program.CombinedOutput()

	var exit *exec.ExitError
	if !errors.As(err, &exit) || exit.ExitCode() != 1 {
		t.Errorf("send ended with %v, want exit code 1", err)
	}

	if !strings.HasPrefix(string(output), "headphonesd: reach the daemon: ") {
		t.Errorf("send wrote %q", output)
	}
}

func TestSendWritesTheAnswer(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())

	output, err := daemon.program("send", `{"address":"`+fakeAddress+`","do":"release"}`).Output()
	if err != nil || string(output) != "{\"ok\":true}\n" {
		t.Errorf("send wrote %q, %v", output, err)
	}
}

func TestSocketIsPrivate(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())

	information, err := os.Stat(filepath.Join(daemon.runtime, "noctalia-headphones.sock"))
	if err != nil {
		t.Fatal(err)
	}

	if permission := information.Mode().Perm(); permission != 0o600 {
		t.Errorf("the socket has mode %o, want 600", permission)
	}
}
