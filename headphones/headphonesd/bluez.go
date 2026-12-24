package main

import (
	"context"
	"fmt"
	"log/slog"
	"maps"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"
)

const (
	bluezName = "org.bluez"

	adapterInterface        = "org.bluez.Adapter1"
	batteryInterface        = "org.bluez.Battery1"
	characteristicInterface = "org.bluez.GattCharacteristic1"
	deviceInterface         = "org.bluez.Device1"
	serviceInterface        = "org.bluez.GattService1"

	objectManagerInterface = "org.freedesktop.DBus.ObjectManager"
	propertiesInterface    = "org.freedesktop.DBus.Properties"
	busInterface           = "org.freedesktop.DBus"

	callTimeout      = 10 * time.Second
	signalBufferSize = 64
)

type properties = map[string]dbus.Variant

// bluez follows the objects of BlueZ: adapters, devices and what they offer.
type bluez struct {
	connection *dbus.Conn

	mutex     sync.Mutex
	objects   map[dbus.ObjectPath]map[string]properties
	listeners map[dbus.ObjectPath]func(value []byte)
	// changed is closed, and replaced, on every change.
	changed chan struct{}
}

func openBluez(ctx context.Context) (*bluez, error) {
	connection, err := dbus.ConnectSystemBus(dbus.WithSignalHandler(dbus.NewSequentialSignalHandler()))
	if err != nil {
		return nil, fmt.Errorf("connect to the system bus: %w", err)
	}

	client := &bluez{
		connection: connection,
		objects:    map[dbus.ObjectPath]map[string]properties{},
		listeners:  map[dbus.ObjectPath]func([]byte){},
		changed:    make(chan struct{}),
	}

	err = client.follow(ctx)
	if err != nil {
		_ = connection.Close() // The error that matters is the first.

		return nil, err
	}

	return client, nil
}

func (client *bluez) follow(ctx context.Context) error {
	matches := [][]dbus.MatchOption{
		{dbus.WithMatchSender(bluezName), dbus.WithMatchInterface(objectManagerInterface)},
		{dbus.WithMatchSender(bluezName), dbus.WithMatchInterface(propertiesInterface)},
		{dbus.WithMatchInterface(busInterface), dbus.WithMatchMember("NameOwnerChanged"), dbus.WithMatchArg(0, bluezName)},
	}

	for _, match := range matches {
		err := client.connection.AddMatchSignalContext(ctx, match...)
		if err != nil {
			return fmt.Errorf("follow BlueZ: %w", err)
		}
	}

	signals := make(chan *dbus.Signal, signalBufferSize)
	client.connection.Signal(signals)
	client.readObjects(ctx)

	go func() {
		for signal := range signals {
			client.handle(ctx, signal)
		}
	}()

	return nil
}

func (client *bluez) close() {
	_ = client.connection.Close() // Nothing is left to do with it.
}

func (client *bluez) handle(ctx context.Context, signal *dbus.Signal) {
	switch signal.Name {
	case objectManagerInterface + ".InterfacesAdded":
		var (
			path       dbus.ObjectPath
			interfaces map[string]properties
		)

		if dbus.Store(signal.Body, &path, &interfaces) == nil {
			client.merge(path, interfaces)
		}
	case objectManagerInterface + ".InterfacesRemoved":
		var (
			path       dbus.ObjectPath
			interfaces []string
		)

		if dbus.Store(signal.Body, &path, &interfaces) == nil {
			client.remove(path, interfaces)
		}
	case propertiesInterface + ".PropertiesChanged":
		client.handleProperties(signal)
	case busInterface + ".NameOwnerChanged":
		client.replaceObjects(nil)

		if owner, isText := signal.Body[len(signal.Body)-1].(string); isText && owner != "" {
			client.readObjects(ctx)
		}
	default:
	}
}

func (client *bluez) handleProperties(signal *dbus.Signal) {
	var (
		name    string
		changes properties
		dropped []string
	)

	if dbus.Store(signal.Body, &name, &changes, &dropped) != nil {
		return
	}

	client.mutex.Lock()
	known := maps.Clone(client.objects[signal.Path][name])
	client.mutex.Unlock()

	maps.DeleteFunc(known, func(property string, _ dbus.Variant) bool { return slices.Contains(dropped, property) })
	client.replace(signal.Path, name, known, changes)

	value, hasValue := changes["Value"]
	if !hasValue || name != characteristicInterface {
		return
	}

	client.mutex.Lock()
	listener := client.listeners[signal.Path]
	client.mutex.Unlock()

	if content, isBytes := value.Value().([]byte); isBytes && listener != nil {
		listener(content)
	}
}

// readObjects reads what BlueZ has. While it is not running there is nothing, and its start brings us back here.
func (client *bluez) readObjects(ctx context.Context) {
	var objects map[dbus.ObjectPath]map[string]properties

	err := client.call(ctx, "/", objectManagerInterface+".GetManagedObjects", &objects)
	if err != nil {
		slog.InfoContext(ctx, "BlueZ does not answer", "error", err)

		return
	}

	client.replaceObjects(objects)
}

func (client *bluez) replaceObjects(objects map[dbus.ObjectPath]map[string]properties) {
	client.mutex.Lock()
	defer client.mutex.Unlock()

	client.objects = map[dbus.ObjectPath]map[string]properties{}
	maps.Copy(client.objects, objects)
	client.announce()
}

func (client *bluez) merge(path dbus.ObjectPath, interfaces map[string]properties) {
	for name, added := range interfaces {
		client.replace(path, name, nil, added)
	}
}

// replace sets an interface to the known properties with the changes. Readers keep the map they have.
func (client *bluez) replace(path dbus.ObjectPath, name string, known, changes properties) {
	merged := properties{}
	maps.Copy(merged, known)
	maps.Copy(merged, changes)

	client.mutex.Lock()
	defer client.mutex.Unlock()

	if client.objects[path] == nil {
		client.objects[path] = map[string]properties{}
	}

	client.objects[path][name] = merged
	client.announce()
}

func (client *bluez) remove(path dbus.ObjectPath, interfaces []string) {
	client.mutex.Lock()
	defer client.mutex.Unlock()

	for _, name := range interfaces {
		delete(client.objects[path], name)
	}

	if len(client.objects[path]) == 0 {
		delete(client.objects, path)
	}

	client.announce()
}

func (client *bluez) announce() {
	close(client.changed)
	client.changed = make(chan struct{})
}

// changes returns a channel that closes on the next change.
func (client *bluez) changes() <-chan struct{} {
	client.mutex.Lock()
	defer client.mutex.Unlock()

	return client.changed
}

// waitFor waits until the objects meet a condition, and says whether they did in time.
func (client *bluez) waitFor(ctx context.Context, timeout time.Duration, isMet func() bool) bool {
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()

	for {
		changes := client.changes()

		if isMet() {
			return true
		}

		select {
		case <-ctx.Done():
			return false
		case <-changes:
		}
	}
}

func (client *bluez) get(path dbus.ObjectPath, name string) properties {
	client.mutex.Lock()
	defer client.mutex.Unlock()

	return client.objects[path][name]
}

// pathsWith returns the objects that have an interface, in a stable order.
func (client *bluez) pathsWith(name string) []dbus.ObjectPath {
	client.mutex.Lock()
	defer client.mutex.Unlock()

	var paths []dbus.ObjectPath

	for path, interfaces := range client.objects {
		if _, hasInterface := interfaces[name]; hasInterface {
			paths = append(paths, path)
		}
	}

	slices.Sort(paths)

	return paths
}

func (client *bluez) listen(path dbus.ObjectPath, listener func(value []byte)) {
	client.mutex.Lock()
	defer client.mutex.Unlock()

	client.listeners[path] = listener
}

func (client *bluez) stopListening(path dbus.ObjectPath) {
	client.mutex.Lock()
	defer client.mutex.Unlock()

	delete(client.listeners, path)
}

// call calls a method and stores its result, unless the result is nil.
func (client *bluez) call(
	ctx context.Context, path dbus.ObjectPath, method string, result any, arguments ...any,
) error {
	ctx, cancel := context.WithTimeout(ctx, callTimeout)
	defer cancel()

	return client.callUntil(ctx, path, method, result, arguments...)
}

// callUntil is a call that may take longer. The deadline is the one of the context.
func (client *bluez) callUntil(
	ctx context.Context, path dbus.ObjectPath, method string, result any, arguments ...any,
) error {
	answer := client.connection.Object(bluezName, path).CallWithContext(ctx, method, 0, arguments...)

	err := answer.Err
	if err == nil && result != nil {
		err = answer.Store(result)
	}

	if err != nil {
		return fmt.Errorf("%s: %w", method[strings.LastIndex(method, ".")+1:], err)
	}

	return nil
}

// property returns a property, or the zero value when it is not there.
func property[T any](known properties, name string) T {
	value, _ := known[name].Value().(T)

	return value
}
