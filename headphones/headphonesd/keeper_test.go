package main

import (
	"testing"

	"github.com/godbus/dbus/v5"
)

func TestModelsAreFoundByTheirWholeName(t *testing.T) {
	t.Parallel()

	for name, want := range map[string]bool{
		"QCY H3 Pro": true, "qcy h3 pro ": true, "SOUNDPEATS Capsule3 Pro+": true,
		"QCY H3": false, "QCY H3 Pro-APP": false, "SOUNDPEATS Capsule3 Pro": false, "": false,
	} {
		if _, isKnown := findModel(name); isKnown != want {
			t.Errorf("findModel(%q) = %t, want %t", name, isKnown, want)
		}
	}
}

func TestReleaseLeavesTheControlsToThePhone(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())
	daemon.connect()

	err := daemon.ask(command{Action: "release"})
	if err != nil {
		t.Fatal(err)
	}

	if known := daemon.awaitStatus(statusReleased); !known.IsConnected {
		t.Error("the audio left too")
	}

	if daemon.bluez.callCount("Disconnect") != 1 {
		t.Error("the controls are still connected")
	}

	if daemon.set(keyGame, "true") == nil {
		t.Error("it took a setting without the controls")
	}

	err = daemon.ask(command{Action: "resume"})
	if err != nil {
		t.Fatal(err)
	}

	daemon.awaitStatus(statusReady)
}

func TestReleaseLastsUntilTheHeadphonesConnectAgain(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())
	daemon.connect()

	err := daemon.ask(command{Action: "release"})
	if err != nil {
		t.Fatal(err)
	}

	daemon.awaitStatus(statusReleased)
	daemon.bluez.hangUp()
	daemon.awaitStatus(statusAway)
	daemon.connect()
}

func TestControlsComeBackAfterADrop(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())
	daemon.connect()

	_ = daemon.bluez.disconnect()

	daemon.awaitStatus(statusConnecting)
	daemon.awaitStatus(statusReady)
}

// The keeper can see the headphones leave before the daemon tells it.
func TestReleaseEndsWithTheConnectionThatTheKeeperSees(t *testing.T) {
	t.Parallel()

	client := &bluez{changed: make(chan struct{})}
	known, _ := findModel(capsuleName)
	kept := newKeeper(client, fakeAudio, known, func() {})
	connect := func(isConnected bool) {
		client.replaceObjects(map[dbus.ObjectPath]map[string]properties{
			fakeAudio: {deviceInterface: {"Connected": dbus.MakeVariant(isConnected)}},
		})
	}

	connect(true)
	kept.release()

	if kept.isWanted() || kept.idleStatus() != statusReleased {
		t.Errorf("status = %q after the release, want %q", kept.idleStatus(), statusReleased)
	}

	connect(false)

	if kept.isWanted() || kept.idleStatus() != statusAway {
		t.Errorf("status = %q without the headphones, want %q", kept.idleStatus(), statusAway)
	}

	connect(true)

	if !kept.isWanted() {
		t.Error("the headphones came back and are still released")
	}
}
