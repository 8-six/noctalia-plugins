package main

import (
	"testing"

	"github.com/godbus/dbus/v5"
)

func TestDaemonSurvivesARestartOfBluez(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())
	daemon.connect()

	daemon.bluez.stop()
	daemon.awaitList(func(list []description) bool { return len(list) == 0 })

	daemon.bluez.start()
	daemon.awaitStatus(statusAway)
	daemon.connect()
}

func TestBluezGivesTheBatteryWithoutTheControls(t *testing.T) {
	daemon := startDaemon(t, newFakeCapsule())

	daemon.bluez.emit("/", objectManagerInterface+".InterfacesAdded", fakeAudio, map[string]properties{
		batteryInterface: {"Percentage": dbus.MakeVariant(byte(70))},
	})
	daemon.bluez.call()
	daemon.await(func(known description) bool {
		return known.Status == statusConnecting && known.State.Battery["main"].Level == 70
	})
}
