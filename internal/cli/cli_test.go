package cli

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCommandNamesAndTargets(t *testing.T) {
	const old = "10.0.0.1:5555"
	const current = "10.0.0.2:5555"
	const explicit = "10.0.0.3:5555"
	fake := filepath.Join(t.TempDir(), "adb")
	if err := os.WriteFile(fake, []byte("#!/bin/sh\ntest \"$3\" = get-state || exit 1\necho device\n"), 0700); err != nil {
		t.Fatal(err)
	}
	t.Setenv("FIRETV_TARGET", old)
	t.Setenv("FIRETV_ADB", fake)
	for _, name := range []string{"tvia", "firetv"} {
		var out, stderr bytes.Buffer
		if Run(name, []string{"--help"}, &out, &stderr) != 0 || !strings.HasPrefix(out.String(), "Usage: "+name+" ") ||
			!strings.Contains(out.String(), strings.ToUpper(name)+"_TARGET") {
			t.Fatal(out.String(), stderr.String())
		}
	}
	check := func(name, want string, args ...string) {
		t.Helper()
		var out, stderr bytes.Buffer
		code := Run(name, append([]string{"connect"}, args...), &out, &stderr)
		var result struct {
			OK     bool
			Target string
		}
		if code != 0 || json.Unmarshal(out.Bytes(), &result) != nil || !result.OK || result.Target != want {
			t.Fatal(name, code, out.String(), stderr.String())
		}
	}
	t.Setenv("TVIA_TARGET", current)
	t.Setenv("TVIA_ADB", fake)
	t.Setenv("FIRETV_ADB", "/usr/bin/false")
	check("tvia", current)
	check("tvia", explicit, "--target", explicit)
	t.Setenv("FIRETV_ADB", fake)
	t.Setenv("TVIA_ADB", "/usr/bin/false")
	check("firetv", old)
	if err := os.Unsetenv("TVIA_TARGET"); err != nil {
		t.Fatal(err)
	}
	if err := os.Unsetenv("TVIA_ADB"); err != nil {
		t.Fatal(err)
	}
	check("tvia", old)
	t.Setenv("TVIA_TARGET", "")
	var out, stderr bytes.Buffer
	if Run("tvia", []string{"connect"}, &out, &stderr) != 1 || !strings.Contains(out.String(), "Set TVIA_TARGET") {
		t.Fatal("empty TVIA_TARGET must not select the legacy target", out.String())
	}
}
