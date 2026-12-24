package main

import (
	"context"
	"fmt"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"
)

const (
	scanTimeout    = 20 * time.Second
	connectTimeout = 30 * time.Second
	connectTries   = 3
	connectPause   = time.Second

	smallestMTU    = 23
	writeOverhead  = 3
	shortUUIDSize  = 8
	hexadecimal    = 16
	shortUUIDWidth = 32
)

// gattTarget says which service to reach, and how the headphones advertise it.
type gattTarget struct {
	service uint16
	company uint16
	name    string
}

// gattLink is a connection to the characteristics of one service, each known by its 16-bit UUID.
type gattLink struct {
	client          *bluez
	device          dbus.ObjectPath
	isOwn           bool
	characteristics map[uint16]dbus.ObjectPath
	notified        []dbus.ObjectPath
	closed          chan struct{}
	closing         sync.Once
}

// openGATT connects to the headphones whose audio side is a device of BlueZ.
func openGATT(ctx context.Context, client *bluez, audio dbus.ObjectPath, target gattTarget) (*gattLink, error) {
	device := audio

	if client.serviceOf(audio, target.service) == "" {
		found, err := findAdvertiser(ctx, client, audio, target)
		if err != nil {
			return nil, err
		}

		device = found
	}

	link := &gattLink{
		client: client,
		device: device,
		isOwn:  !property[bool](client.get(device, deviceInterface), "Connected"),
		closed: make(chan struct{}),
	}

	err := link.connect(ctx, target.service)
	if err != nil {
		link.close() //nolint:contextcheck // It cleans up after a cancellation too.

		return nil, err
	}

	go link.watch()

	return link, nil
}

func (link *gattLink) connect(ctx context.Context, service uint16) error {
	err := link.connectDevice(ctx)
	if err != nil {
		return err
	}

	isResolved := func() bool {
		return property[bool](link.client.get(link.device, deviceInterface), "ServicesResolved")
	}

	if !link.client.waitFor(ctx, connectTimeout, isResolved) {
		return fmt.Errorf("%w: the services of %s", errNotFound, link.device)
	}

	parent := link.client.serviceOf(link.device, service)
	if parent == "" {
		return fmt.Errorf("%w: service %04x", errNotFound, service)
	}

	link.characteristics = link.client.characteristicsOf(parent)

	return nil
}

func (link *gattLink) connectDevice(ctx context.Context) error {
	ctx, cancel := context.WithTimeout(ctx, connectTimeout)
	defer cancel()

	var err error

	for try := range connectTries {
		err = link.client.callUntil(ctx, link.device, deviceInterface+".Connect", nil)
		if err == nil {
			return nil
		}

		select {
		case <-ctx.Done():
			return err
		case <-time.After(time.Duration(try+1) * connectPause):
		}
	}

	return err
}

// watch ends the link when the headphones disconnect.
func (link *gattLink) watch() {
	for {
		changes := link.client.changes()

		if !property[bool](link.client.get(link.device, deviceInterface), "Connected") {
			link.end()
		}

		select {
		case <-link.closed:
			return
		case <-changes:
		}
	}
}

func (link *gattLink) end() {
	link.closing.Do(func() { close(link.closed) })
}

func (link *gattLink) done() <-chan struct{} {
	return link.closed
}

// close ends the connection, unless something else made it. It runs after a cancellation too, so it has its own time.
func (link *gattLink) close() {
	link.end()

	ctx, cancel := context.WithTimeout(context.Background(), callTimeout)
	defer cancel()

	for _, path := range link.notified {
		link.client.stopListening(path)
	}

	if link.isOwn {
		_ = link.client.call(ctx, link.device, deviceInterface+".Disconnect", nil) // It may be gone already.

		return
	}

	for _, path := range link.notified {
		_ = link.client.call(ctx, path, characteristicInterface+".StopNotify", nil) // Same here.
	}
}

func (link *gattLink) has(characteristic uint16) bool {
	return link.characteristics[characteristic] != ""
}

func (link *gattLink) path(characteristic uint16) (dbus.ObjectPath, error) {
	path := link.characteristics[characteristic]
	if path == "" {
		return "", fmt.Errorf("%w: characteristic %04x", errNotFound, characteristic)
	}

	return path, nil
}

func (link *gattLink) read(ctx context.Context, characteristic uint16) ([]byte, error) {
	path, err := link.path(characteristic)
	if err != nil {
		return nil, err
	}

	var value []byte

	err = link.client.call(ctx, path, characteristicInterface+".ReadValue", &value, properties{})

	return value, link.explain(err)
}

func (link *gattLink) write(ctx context.Context, characteristic uint16, data []byte) error {
	path, err := link.path(characteristic)
	if err != nil {
		return err
	}

	kind := "request"

	if slices.Contains(
		property[[]string](link.client.get(path, characteristicInterface), "Flags"), "write-without-response",
	) {
		kind = "command"
	}

	options := properties{"type": dbus.MakeVariant(kind)}

	return link.explain(link.client.call(ctx, path, characteristicInterface+".WriteValue", nil, data, options))
}

// writeSize returns how many bytes fit in one write.
func (link *gattLink) writeSize(characteristic uint16) int {
	known := link.client.get(link.characteristics[characteristic], characteristicInterface)

	return max(smallestMTU, int(property[uint16](known, "MTU"))) - writeOverhead
}

// notify hands every value the headphones announce to a listener, which must not wait.
func (link *gattLink) notify(ctx context.Context, characteristic uint16, listener func(value []byte)) error {
	path, err := link.path(characteristic)
	if err != nil {
		return err
	}

	link.client.listen(path, listener)
	link.notified = append(link.notified, path)

	return link.explain(link.client.call(ctx, path, characteristicInterface+".StartNotify", nil))
}

// explain says that the connection ended when that is why a call failed.
func (link *gattLink) explain(err error) error {
	if err == nil {
		return nil
	}

	select {
	case <-link.closed:
		return errClosed
	default:
		return err
	}
}

// findAdvertiser scans for the control side of headphones, which has an address of its own.
func findAdvertiser(
	ctx context.Context, client *bluez, audio dbus.ObjectPath, target gattTarget,
) (dbus.ObjectPath, error) {
	known := client.get(audio, deviceInterface)
	adapter := property[dbus.ObjectPath](known, "Adapter")
	address := property[string](known, "Address")

	filter := properties{"Transport": dbus.MakeVariant("le")}

	err := client.call(ctx, adapter, adapterInterface+".SetDiscoveryFilter", nil, filter)
	if err != nil {
		return "", err
	}

	err = client.call(ctx, adapter, adapterInterface+".StartDiscovery", nil)
	if err != nil {
		return "", err
	}

	defer func() {
		// The scan has to end even after a cancellation.
		_ = client.call(context.WithoutCancel(ctx), adapter, adapterInterface+".StopDiscovery", nil)
	}()

	var found dbus.ObjectPath

	isFound := func() bool {
		found = client.advertiserOf(address, target.company)

		return found != ""
	}

	if client.waitFor(ctx, scanTimeout, isFound) {
		return found, nil
	}

	// Some firmware may name no address. A single pair of this model nearby is ours.
	near := client.advertisersNamed(target)
	if len(near) == 1 && ctx.Err() == nil {
		return near[0], nil
	}

	return "", fmt.Errorf("%w: the headphones in the scan, maybe because another app has them", errNotFound)
}

func (client *bluez) advertiserOf(address string, company uint16) dbus.ObjectPath {
	for path, data := range client.advertisements(company) {
		if slices.Contains(advertisedAddresses(data), address) {
			return path
		}
	}

	return ""
}

func (client *bluez) advertisersNamed(target gattTarget) []dbus.ObjectPath {
	var paths []dbus.ObjectPath

	for path := range client.advertisements(target.company) {
		if strings.HasPrefix(property[string](client.get(path, deviceInterface), "Name"), target.name) {
			paths = append(paths, path)
		}
	}

	return paths
}

// advertisements returns what the devices nearby advertise for a company.
func (client *bluez) advertisements(company uint16) map[dbus.ObjectPath][]byte {
	found := map[dbus.ObjectPath][]byte{}

	for _, path := range client.pathsWith(deviceInterface) {
		device := client.get(path, deviceInterface)

		// Without a signal strength the device is a memory of an earlier scan.
		if _, isNear := device["RSSI"]; !isNear && !property[bool](device, "Connected") {
			continue
		}

		data, isBytes := property[map[uint16]dbus.Variant](device, "ManufacturerData")[company].Value().([]byte)
		if isBytes {
			found[path] = data
		}
	}

	return found
}

// advertisedAddresses returns the addresses of the audio side that an advertisement names. They come in an odd order,
// and earbuds have a second one, of the other bud.
func advertisedAddresses(data []byte) []string {
	var addresses []string

	for _, order := range [][]int{{12, 11, 13, 16, 15, 14}, {19, 18, 20, 23, 22, 21}} {
		if len(data) <= slices.Max(order) {
			break
		}

		parts := make([]string, 0, len(order))

		for _, position := range order {
			parts = append(parts, fmt.Sprintf("%02X", data[position]))
		}

		addresses = append(addresses, strings.Join(parts, ":"))
	}

	return addresses
}

func (client *bluez) serviceOf(device dbus.ObjectPath, service uint16) dbus.ObjectPath {
	for _, path := range client.pathsWith(serviceInterface) {
		known := client.get(path, serviceInterface)

		if property[dbus.ObjectPath](known, "Device") == device && shortUUID(known) == service {
			return path
		}
	}

	return ""
}

func (client *bluez) characteristicsOf(service dbus.ObjectPath) map[uint16]dbus.ObjectPath {
	characteristics := map[uint16]dbus.ObjectPath{}

	for _, path := range client.pathsWith(characteristicInterface) {
		known := client.get(path, characteristicInterface)

		if property[dbus.ObjectPath](known, "Service") == service {
			characteristics[shortUUID(known)] = path
		}
	}

	return characteristics
}

// shortUUID returns the 16 bits of a UUID that has only those of its own, or 0.
func shortUUID(known properties) uint16 {
	short, isStandard := strings.CutSuffix(property[string](known, "UUID"), "-0000-1000-8000-00805f9b34fb")
	if !isStandard || len(short) != shortUUIDSize {
		return 0
	}

	number, err := strconv.ParseUint(short, hexadecimal, shortUUIDWidth)
	if err != nil {
		return 0
	}

	return uint16(number)
}
