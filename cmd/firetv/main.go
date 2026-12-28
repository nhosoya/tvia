package main

import (
	"io"
	"os"

	"github.com/nhosoya/tvia/internal/cli"
)

func main() { os.Exit(run(os.Args[1:], os.Stdout, os.Stderr)) }

func run(args []string, stdout, stderr io.Writer) int {
	return cli.Run("firetv", args, stdout, stderr)
}
