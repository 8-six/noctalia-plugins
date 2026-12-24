// Headphonesd keeps the controls of Bluetooth headphones connected, for the headphones plugin of Noctalia.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/signal"
	"time"

	"github.com/spf13/cobra"
	"golang.org/x/sys/unix"
)

// The daemon answers before this, even when it gives up.
const sendTimeout = commandTimeout + 5*time.Second

var errNoAnswer = errors.New("the daemon closed the connection")

func main() {
	// A write to a closed output returns an error instead, so the headphones are disconnected first.
	signal.Ignore(unix.SIGPIPE)

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, unix.SIGTERM, unix.SIGHUP)

	err := run(ctx, os.Args[1:])

	stop()

	if err != nil {
		_, _ = fmt.Fprintln(os.Stderr, "headphonesd:", err)

		os.Exit(1)
	}
}

func run(ctx context.Context, args []string) error {
	root := &cobra.Command{
		Use:           "headphonesd",
		Short:         "Keeps the controls of Bluetooth headphones connected, for Noctalia",
		SilenceErrors: true,
		SilenceUsage:  true,
	}
	root.CompletionOptions.SetDefaultShellCompDirective(cobra.ShellCompDirectiveNoFileComp)
	root.SetArgs(args)

	root.AddCommand(
		&cobra.Command{
			Use:   "run",
			Short: "Follow the paired headphones and write a line of JSON for each change",
			Args:  cobra.NoArgs,
			RunE:  func(command *cobra.Command, _ []string) error { return runDaemon(command.Context(), os.Stdout) },
		},
		&cobra.Command{
			Use:   "send command",
			Short: "Hand a command in JSON to the running daemon and write its answer",
			Args:  cobra.ExactArgs(1),
			RunE: func(command *cobra.Command, args []string) error {
				return send(command.Context(), command.OutOrStdout(), args[0])
			},
		},
	)

	return root.ExecuteContext(ctx)
}

func send(ctx context.Context, output io.Writer, requested string) error {
	ctx, cancel := context.WithTimeout(ctx, sendTimeout)
	defer cancel()

	var dialer net.Dialer

	connection, err := dialer.DialContext(ctx, "unix", socketPath())
	if err != nil {
		return fmt.Errorf("reach the daemon: %w", err)
	}
	defer connection.Close() //nolint:errcheck // The answer has arrived, or never will.

	_ = connection.SetDeadline(time.Now().Add(sendTimeout)) // It fails only when closed, as the next write does.

	_, err = fmt.Fprintln(connection, requested)
	if err != nil {
		return fmt.Errorf("send the command: %w", err)
	}

	line, err := bufio.NewReader(connection).ReadBytes('\n')
	if err != nil {
		return errNoAnswer
	}

	var result answer

	err = json.Unmarshal(line, &result)
	if err != nil {
		return fmt.Errorf("read the answer: %w", err)
	}

	if !result.IsDone {
		return fmt.Errorf("%w: %s", errRefused, result.Problem)
	}

	_, _ = output.Write(line)

	return nil
}
