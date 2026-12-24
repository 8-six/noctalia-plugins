package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestSecondDaemonLeavesTheFirstAlone(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())

	output, err := daemon.program("run").CombinedOutput()
	if err == nil || !strings.Contains(string(output), errRunning.Error()) {
		t.Errorf("the second one wrote %q, %v", output, err)
	}

	daemon.connect()
	daemon.mustSet(keyGame, "true")
}

func TestDaemonCleansUpWhenNoctaliaStopsIt(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())
	daemon.connect()

	err := daemon.stop()
	if err != nil {
		t.Errorf("it ended with %v:\n%s", err, &daemon.log)
	}

	if daemon.bluez.callCount("Disconnect") != 1 {
		t.Error("the controls are still connected")
	}

	_, err = os.Stat(filepath.Join(daemon.runtime, "noctalia-headphones.sock"))
	if !os.IsNotExist(err) {
		t.Errorf("the socket is still there: %v", err)
	}
}

func TestDaemonEndsWhenNobodyReadsIt(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())

	_ = daemon.output.Close() // As when Noctalia crashes.

	err := daemon.wait()
	if err != nil {
		t.Errorf("it ended with %v:\n%s", err, &daemon.log)
	}
}

func TestUnpairedHeadphonesLeaveTheList(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())

	daemon.bluez.set(fakeAudio, "Paired", false)
	daemon.awaitList(func(list []description) bool { return len(list) == 0 })

	daemon.bluez.set(fakeAudio, "Paired", true)
	daemon.awaitStatus(statusAway)
}

func TestDaemonRefusesWhatItDoesNotKnow(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())

	for _, requested := range []string{
		`{"address":"` + fakeAddress + `","do":"explode"}`,
		`{"address":"00:00:00:00:00:00","do":"release"}`,
		`not JSON`,
		`{"address":"` + strings.Repeat("0", longestCommand) + `"}`,
	} {
		output, err := daemon.program("send", requested).CombinedOutput()
		if err == nil {
			t.Errorf("send %.40s wrote %q", requested, output)
		}
	}
}
