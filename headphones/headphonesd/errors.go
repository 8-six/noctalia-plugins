package main

import "errors"

var (
	errClosed      = errors.New("the connection ended")
	errNotFound    = errors.New("not found")
	errRefused     = errors.New("not accepted")
	errSilent      = errors.New("no answer")
	errWrongModel  = errors.New("this is another model")
	errUnavailable = errors.New("the controls are not connected")
)
