package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func runCLI(t *testing.T, stdin string, args ...string) (int, string, string) {
	t.Helper()
	var out, errb bytes.Buffer
	code := run(args, strings.NewReader(stdin), &out, &errb)
	return code, out.String(), errb.String()
}

func TestUsage(t *testing.T) {
	if code, _, e := runCLI(t, ""); code != exitUsage || !strings.Contains(e, "usage") {
		t.Errorf("no command: %d %q", code, e)
	}
	if code, _, e := runCLI(t, "", "nope"); code != exitUsage || !strings.Contains(e, "unknown command") {
		t.Errorf("unknown command: %d %q", code, e)
	}
	if code, out, _ := runCLI(t, "", "version"); code != exitOK || strings.TrimSpace(out) == "" {
		t.Errorf("version: %d %q", code, out)
	}
	if code, _, _ := runCLI(t, "", "lint", "a", "b"); code != exitUsage {
		t.Errorf("two arguments: %d", code)
	}
}

func TestLintClean(t *testing.T) {
	code, out, _ := runCLI(t, "A short line.\n", "lint")
	if code != exitOK || !strings.Contains(out, "clean") {
		t.Errorf("stdin: %d %q", code, out)
	}
	if code, _, _ := runCLI(t, "A short line.\n", "lint", "-"); code != exitOK {
		t.Errorf("dash: %d", code)
	}
	if code, _, _ := runCLI(t, "", "lint", "A short line."); code != exitOK {
		t.Errorf("inline text: %d", code)
	}
}

func TestLintFinding(t *testing.T) {
	code, out, e := runCLI(t, "", "lint", "We utilize it.")
	if code != exitLint {
		t.Errorf("exit %d. Want %d", code, exitLint)
	}
	if !strings.Contains(out, "line 1: ASD-STE100 avoids 'utilize'") || !strings.Contains(out, "  > utilize") {
		t.Errorf("stdout: %q", out)
	}
	if !strings.Contains(e, "finding(s) above") {
		t.Errorf("stderr: %q", e)
	}
}

func TestLintFile(t *testing.T) {
	dir := t.TempDir()
	p := filepath.Join(dir, "draft.md")
	if err := os.WriteFile(p, []byte("# Title here\n\nA short line.\n\nWe utilize it.\n"), 0o600); err != nil {
		t.Fatal(err)
	}
	code, out, _ := runCLI(t, "", "lint", p)
	if code != exitLint || !strings.Contains(out, "line 5:") {
		t.Errorf("file: %d %q", code, out)
	}
}

func TestLintNoInput(t *testing.T) {
	if code, _, e := runCLI(t, "", "lint"); code != exitNoTool || !strings.Contains(e, "no input") {
		t.Errorf("empty stdin: %d %q", code, e)
	}
}
