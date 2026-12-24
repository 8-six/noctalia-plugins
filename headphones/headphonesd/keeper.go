package main

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"slices"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"
)

const (
	statusAway        = "away"
	statusConnecting  = "connecting"
	statusReady       = "ready"
	statusRestarting  = "restarting"
	statusReleased    = "released"
	statusFailed      = "failed"
	statusUnsupported = "unsupported"

	// The audio connects first.
	audioHeadStart  = 1500 * time.Millisecond
	refreshInterval = 2 * time.Minute
	restartTime     = 45 * time.Second
	shortestRetry   = 2 * time.Second
	longestRetry    = time.Minute
	quietFailures   = 1
)

type model struct {
	name     string
	features features
	open     func(ctx context.Context, client *bluez, audio dbus.ObjectPath, onChange func()) (headset, error)
}

// findModel returns the model with exactly this name, since similar names are other models.
func findModel(name string) (model, bool) {
	models := []model{
		{name: h3ProName, features: h3ProFeatures(), open: openH3Pro},
		{name: capsuleName, features: capsuleFeatures(), open: openCapsule},
	}

	index := slices.IndexFunc(models, func(known model) bool {
		return strings.EqualFold(known.name, strings.TrimSpace(name))
	})
	if index < 0 {
		return model{}, false
	}

	return models[index], true
}

// keeper keeps the controls of one paired pair of headphones connected while it plays on this computer.
type keeper struct {
	client   *bluez
	path     dbus.ObjectPath
	model    model
	onChange func()
	wake     chan struct{}

	// applying is held while a setting changes.
	applying sync.Mutex

	mutex       sync.Mutex
	status      string
	problem     string
	session     headset
	isReleased  bool
	restartEnds time.Time
}

// description is what the panel shows of one pair of headphones.
type description struct {
	Address     string   `json:"address"`
	Name        string   `json:"name"`
	Status      string   `json:"status"`
	IsConnected bool     `json:"connected"`
	Problem     string   `json:"error,omitempty"`
	Features    features `json:"features"`
	Restarting  []string `json:"restarts"`
	State       state    `json:"state"`
}

func newKeeper(client *bluez, path dbus.ObjectPath, known model, onChange func()) *keeper {
	return &keeper{
		client:   client,
		path:     path,
		model:    known,
		onChange: onChange,
		wake:     make(chan struct{}, 1),
		status:   statusAway,
	}
}

func (keeper *keeper) device() properties {
	return keeper.client.get(keeper.path, deviceInterface)
}

func (keeper *keeper) isConnected() bool {
	return property[bool](keeper.device(), "Connected")
}

func (keeper *keeper) describe() description {
	keeper.mutex.Lock()
	defer keeper.mutex.Unlock()

	device := keeper.device()
	described := description{
		Address:     property[string](device, "Address"),
		Name:        property[string](device, "Name"),
		Status:      keeper.status,
		IsConnected: property[bool](device, "Connected"),
		Problem:     keeper.problem,
		Features:    keeper.model.features,
		Restarting:  []string{},
	}

	if keeper.session != nil {
		described.State, described.Restarting = keeper.session.describe()

		return described
	}

	// The audio side knows a level too, while the controls are not connected.
	level := property[byte](keeper.client.get(keeper.path, batteryInterface), "Percentage")
	if described.IsConnected && level > 0 {
		described.State.Battery = map[string]battery{"main": {Level: int(level)}}
	}

	return described
}

// notice makes the keeper look at the audio side again.
func (keeper *keeper) notice() {
	if !keeper.isConnected() {
		keeper.setReleased(false)
	}

	keeper.wakeUp()
}

func (keeper *keeper) wakeUp() {
	select {
	case keeper.wake <- struct{}{}:
	default:
	}
}

func (keeper *keeper) setReleased(isReleased bool) {
	keeper.mutex.Lock()
	defer keeper.mutex.Unlock()

	keeper.isReleased = isReleased
}

// release leaves the controls to another device until the headphones connect again.
func (keeper *keeper) release() {
	keeper.setReleased(true)
	keeper.wakeUp()
}

func (keeper *keeper) resume() {
	keeper.setReleased(false)
	keeper.wakeUp()
}

func (keeper *keeper) apply(ctx context.Context, key string, value json.RawMessage) error {
	keeper.applying.Lock()
	defer keeper.applying.Unlock()

	keeper.mutex.Lock()
	session := keeper.session
	keeper.mutex.Unlock()

	if session == nil {
		return errUnavailable
	}

	if _, restarting := session.describe(); slices.Contains(restarting, key) {
		keeper.mutex.Lock()
		keeper.restartEnds = time.Now().Add(restartTime)
		keeper.mutex.Unlock()
	}

	return session.apply(ctx, key, value)
}

// run connects whenever the headphones are here, until the context ends.
func (keeper *keeper) run(ctx context.Context) {
	retry := shortestRetry
	failures := 0

	for ctx.Err() == nil {
		if !keeper.isWanted() {
			retry, failures = shortestRetry, 0

			keeper.setStatus(ctx, keeper.idleStatus(), nil)
			keeper.sleep(ctx, keeper.restartLeft())

			continue
		}

		if keeper.restartLeft() > 0 {
			keeper.setStatus(ctx, statusRestarting, nil)
		} else if failures <= quietFailures {
			keeper.setStatus(ctx, statusConnecting, nil)
		}

		err := keeper.hold(ctx)

		switch {
		case err == nil:
			retry, failures = shortestRetry, 0
		case errors.Is(err, errWrongModel):
			keeper.setStatus(ctx, statusUnsupported, err)
			keeper.waitUnwanted(ctx)
		default:
			slog.WarnContext(ctx, "could not connect", "device", keeper.path, "error", err)

			failures++

			if failures > quietFailures && keeper.restartLeft() == 0 {
				keeper.setStatus(ctx, statusFailed, err)
			}

			keeper.sleep(ctx, retry)

			retry = min(retry+retry, longestRetry)
		}
	}
}

// isWanted says whether to connect the controls. A release ends when the headphones leave.
func (keeper *keeper) isWanted() bool {
	isConnected := keeper.isConnected()

	keeper.mutex.Lock()
	defer keeper.mutex.Unlock()

	keeper.isReleased = keeper.isReleased && isConnected

	return isConnected && !keeper.isReleased
}

// idleStatus explains why the controls are not wanted.
func (keeper *keeper) idleStatus() string {
	keeper.mutex.Lock()
	isReleased := keeper.isReleased
	keeper.mutex.Unlock()

	switch {
	case isReleased:
		return statusReleased
	case keeper.restartLeft() > 0:
		return statusRestarting
	default:
		return statusAway
	}
}

func (keeper *keeper) restartLeft() time.Duration {
	keeper.mutex.Lock()
	defer keeper.mutex.Unlock()

	return max(0, time.Until(keeper.restartEnds))
}

// sleep waits to be woken up, at most for a time unless it is 0.
func (keeper *keeper) sleep(ctx context.Context, limit time.Duration) {
	var timeout <-chan time.Time
	if limit > 0 {
		timeout = time.After(limit)
	}

	select {
	case <-ctx.Done():
	case <-keeper.wake:
	case <-timeout:
	}
}

func (keeper *keeper) waitUnwanted(ctx context.Context) {
	for ctx.Err() == nil && keeper.isWanted() {
		keeper.sleep(ctx, 0)
	}
}

// hold opens a session and stays until it ends or is no longer wanted. Only then there is no error.
func (keeper *keeper) hold(ctx context.Context) error {
	wanted, cancel := context.WithCancel(ctx)

	var waiting sync.WaitGroup

	waiting.Go(func() {
		keeper.waitUnwanted(wanted)
		cancel()
	})

	defer waiting.Wait()
	defer cancel()

	select {
	case <-wanted.Done():
		return nil
	case <-time.After(audioHeadStart):
	}

	session, err := keeper.model.open(wanted, keeper.client, keeper.path, keeper.onChange)
	if err == nil {
		defer session.close()

		err = session.load(wanted)
	}

	if wanted.Err() != nil {
		return nil
	}

	if err != nil {
		return err
	}

	keeper.setSession(session)
	defer keeper.setSession(nil)

	keeper.setStatus(ctx, statusReady, nil)

	return keeper.watch(wanted, session)
}

func (keeper *keeper) setSession(session headset) {
	keeper.mutex.Lock()
	defer keeper.mutex.Unlock()

	keeper.session = session

	if session != nil {
		keeper.restartEnds = time.Time{}
	}
}

func (keeper *keeper) watch(ctx context.Context, session headset) error {
	ticker := time.NewTicker(refreshInterval)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return nil
		case <-session.done():
			return nil
		case <-ticker.C:
			err := session.refresh(ctx)
			if err != nil && ctx.Err() == nil {
				return err
			}
		}
	}
}

func (keeper *keeper) setStatus(ctx context.Context, status string, problem error) {
	var explanation string
	if problem != nil {
		explanation = problem.Error()
	}

	keeper.mutex.Lock()

	if keeper.status != status {
		slog.InfoContext(ctx, "changed", "device", keeper.path, "status", status)
	}

	keeper.status = status
	keeper.problem = explanation
	keeper.mutex.Unlock()
	keeper.onChange()
}
