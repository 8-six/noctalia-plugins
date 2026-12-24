package main

import (
	"bufio"
	"fmt"
	"maps"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"

	"github.com/godbus/dbus/v5"
)

const (
	fakeAdapter = dbus.ObjectPath("/org/bluez/hci0")
	fakeAudio   = fakeAdapter + "/dev_audio"
	fakeControl = fakeAdapter + "/dev_control"
	fakeService = fakeControl + "/service0001"

	fakeAddress = "F0:F1:F2:00:00:01"
)

// fakeHeadphones is the control side of a pair of headphones.
type fakeHeadphones interface {
	advertise() fakeAdvertisement
	read(characteristic uint16) []byte
	write(characteristic uint16, data []byte)
	// attach hands over what the fake uses to announce and to leave.
	attach(notify func(characteristic uint16, value []byte), restart func())
}

type fakeAdvertisement struct {
	name    string
	company uint16
	service uint16
	mtu     uint16
	// characteristics has the flags of each.
	characteristics map[uint16][]string
}

// fakeBluez is BlueZ on a bus of its own, with one paired pair of headphones.
type fakeBluez struct {
	t          *testing.T
	busAddress string
	connection *dbus.Conn
	headphones fakeHeadphones
	// advertised is what the advertisement says about the audio side.
	advertised []byte

	mutex   sync.Mutex
	objects map[dbus.ObjectPath]map[string]properties
	calls   map[string]int
}

func startBluez(t *testing.T, headphones fakeHeadphones) *fakeBluez {
	t.Helper()

	address := "unix:path=" + filepath.Join(t.TempDir(), "bus")
	command := exec.CommandContext(t.Context(),
		"dbus-daemon", "--session", "--nofork", "--print-address", "--address="+address)

	output, err := command.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}

	err = command.Start()
	if err != nil {
		t.Fatal(err)
	}

	t.Cleanup(func() { _ = command.Wait() }) // The context of the test kills it.

	// It prints the address once it listens.
	busAddress, err := bufio.NewReader(output).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}

	fake := &fakeBluez{
		t:          t,
		busAddress: strings.TrimSpace(busAddress),
		headphones: headphones,
		advertised: fakeManufacturerData(fakeAddress),
		calls:      map[string]int{},
	}
	headphones.attach(fake.notify, fake.hangUp)
	fake.start()

	return fake
}

// fakeManufacturerData names an address of the audio side in the odd order of QCY.
func fakeManufacturerData(address string) []byte {
	data := make([]byte, 24)
	parts := strings.Split(address, ":")

	for index, position := range []int{12, 11, 13, 16, 15, 14} {
		_, _ = fmt.Sscanf(parts[index], "%X", &data[position]) // The tests write the address.
	}

	return data
}

// start puts BlueZ on the bus, with the headphones paired and not connected.
func (fake *fakeBluez) start() {
	fake.t.Helper()

	connection, err := dbus.Connect(fake.busAddress)
	if err != nil {
		fake.t.Fatal(err)
	}

	fake.t.Cleanup(func() { _ = connection.Close() }) // A test that stopped it closed it already.

	advertisement := fake.headphones.advertise()

	fake.mutex.Lock()
	fake.connection = connection
	fake.objects = map[dbus.ObjectPath]map[string]properties{
		fakeAdapter: {adapterInterface: {}},
		fakeAudio: {deviceInterface: {
			"Adapter":   dbus.MakeVariant(fakeAdapter),
			"Address":   dbus.MakeVariant(fakeAddress),
			"Connected": dbus.MakeVariant(false),
			"Name":      dbus.MakeVariant(advertisement.name),
			"Paired":    dbus.MakeVariant(true),
		}},
	}
	fake.mutex.Unlock()

	fake.export("/", objectManagerInterface, map[string]any{"GetManagedObjects": fake.managedObjects})
	fake.export(fakeAdapter, adapterInterface, map[string]any{
		"SetDiscoveryFilter": func(properties) *dbus.Error { return nil },
		"StartDiscovery":     fake.scan,
		"StopDiscovery":      func() *dbus.Error { return fake.count("StopDiscovery") },
	})
	fake.export(fakeControl, deviceInterface, map[string]any{
		"Connect":    fake.connect,
		"Disconnect": fake.disconnect,
	})

	for characteristic := range advertisement.characteristics {
		fake.export(characteristicPath(characteristic), characteristicInterface, map[string]any{
			"ReadValue": func(properties) ([]byte, *dbus.Error) { return fake.headphones.read(characteristic), nil },
			"WriteValue": func(data []byte, _ properties) *dbus.Error {
				return fake.receive(characteristic, data)
			},
			"StartNotify": func() *dbus.Error { return nil },
			"StopNotify":  func() *dbus.Error { return nil },
		})
	}

	reply, err := connection.RequestName(bluezName, dbus.NameFlagDoNotQueue)
	if err != nil || reply != dbus.RequestNameReplyPrimaryOwner {
		fake.t.Fatal("take the name of BlueZ:", reply, err)
	}
}

// stop takes BlueZ off the bus, as when its service restarts.
func (fake *fakeBluez) stop() {
	_ = fake.connection.Close() // Nothing is left to do with it.
}

func characteristicPath(characteristic uint16) dbus.ObjectPath {
	return dbus.ObjectPath(fmt.Sprintf("%s/char%04x", fakeService, characteristic))
}

func (fake *fakeBluez) export(path dbus.ObjectPath, name string, methods map[string]any) {
	fake.t.Helper()

	err := fake.connection.ExportMethodTable(methods, path, name)
	if err != nil {
		fake.t.Fatal(err)
	}
}

func (fake *fakeBluez) managedObjects() (map[dbus.ObjectPath]map[string]properties, *dbus.Error) {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	return maps.Clone(fake.objects), nil
}

func (fake *fakeBluez) count(call string) *dbus.Error {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	fake.calls[call]++

	return nil
}

func (fake *fakeBluez) callCount(call string) int {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	return fake.calls[call]
}

func (fake *fakeBluez) emit(path dbus.ObjectPath, signal string, values ...any) {
	_ = fake.connection.Emit(path, signal, values...) // A test that stopped BlueZ expects nothing from it.
}

func (fake *fakeBluez) add(path dbus.ObjectPath, name string, known properties) {
	fake.mutex.Lock()
	fake.objects[path] = map[string]properties{name: known}
	fake.mutex.Unlock()

	fake.emit("/", objectManagerInterface+".InterfacesAdded", path, map[string]properties{name: known})
}

func (fake *fakeBluez) remove(path dbus.ObjectPath, name string) {
	fake.mutex.Lock()
	delete(fake.objects, path)
	fake.mutex.Unlock()

	fake.emit("/", objectManagerInterface+".InterfacesRemoved", path, []string{name})
}

func (fake *fakeBluez) set(path dbus.ObjectPath, property string, value any) {
	changes := properties{property: dbus.MakeVariant(value)}

	fake.mutex.Lock()

	changed := maps.Clone(fake.objects[path][deviceInterface])
	maps.Copy(changed, changes)
	fake.objects[path] = map[string]properties{deviceInterface: changed}

	fake.mutex.Unlock()

	fake.emit(path, propertiesInterface+".PropertiesChanged", deviceInterface, changes, []string{})
}

func (fake *fakeBluez) isKnown(path dbus.ObjectPath) bool {
	fake.mutex.Lock()
	defer fake.mutex.Unlock()

	return fake.objects[path] != nil
}

// call is the headphones connecting their audio, as when they are turned on.
func (fake *fakeBluez) call() {
	fake.set(fakeAudio, "Connected", true)
}

// hangUp is the headphones turning off, or restarting.
func (fake *fakeBluez) hangUp() {
	_ = fake.disconnect()

	fake.set(fakeAudio, "Connected", false)
}

func (fake *fakeBluez) scan() *dbus.Error {
	advertisement := fake.headphones.advertise()

	fake.add(fakeControl, deviceInterface, properties{
		"Connected": dbus.MakeVariant(false),
		"ManufacturerData": dbus.MakeVariant(map[uint16]dbus.Variant{
			advertisement.company: dbus.MakeVariant(fake.advertised),
		}),
		"Name":             dbus.MakeVariant(advertisement.name),
		"RSSI":             dbus.MakeVariant(int16(-50)),
		"ServicesResolved": dbus.MakeVariant(false),
	})

	return fake.count("StartDiscovery")
}

func (fake *fakeBluez) connect() *dbus.Error {
	advertisement := fake.headphones.advertise()

	fake.set(fakeControl, "Connected", true)
	fake.add(fakeService, serviceInterface, properties{
		"Device": dbus.MakeVariant(fakeControl),
		"UUID":   dbus.MakeVariant(fakeUUID(advertisement.service)),
	})

	for characteristic, flags := range advertisement.characteristics {
		fake.add(characteristicPath(characteristic), characteristicInterface, properties{
			"Flags":   dbus.MakeVariant(flags),
			"MTU":     dbus.MakeVariant(advertisement.mtu),
			"Service": dbus.MakeVariant(fakeService),
			"UUID":    dbus.MakeVariant(fakeUUID(characteristic)),
		})
	}

	fake.set(fakeControl, "ServicesResolved", true)

	return fake.count("Connect")
}

func (fake *fakeBluez) disconnect() *dbus.Error {
	if fake.isKnown(fakeControl) {
		fake.set(fakeControl, "Connected", false)
		fake.set(fakeControl, "ServicesResolved", false)
	}

	for characteristic := range fake.headphones.advertise().characteristics {
		fake.remove(characteristicPath(characteristic), characteristicInterface)
	}

	fake.remove(fakeService, serviceInterface)

	return fake.count("Disconnect")
}

func fakeUUID(short uint16) string {
	return fmt.Sprintf("%08x-0000-1000-8000-00805f9b34fb", short)
}

func (fake *fakeBluez) receive(characteristic uint16, data []byte) *dbus.Error {
	if limit := int(fake.headphones.advertise().mtu) - writeOverhead; len(data) > limit {
		fake.t.Errorf("a write of %d bytes, want at most %d", len(data), limit)
	}

	fake.headphones.write(characteristic, slices.Clone(data))

	return nil
}

// notify announces a value, in pieces that fit.
func (fake *fakeBluez) notify(characteristic uint16, value []byte) {
	for piece := range slices.Chunk(value, int(fake.headphones.advertise().mtu)-writeOverhead) {
		fake.emit(characteristicPath(characteristic), propertiesInterface+".PropertiesChanged",
			characteristicInterface, properties{"Value": dbus.MakeVariant(piece)}, []string{})
	}
}
