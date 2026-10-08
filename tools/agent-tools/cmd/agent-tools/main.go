// Command agent-tools is the one program of the agent-standards tooling. Phase 0 of the plan holds
// one command: lint.
package main

import (
	"fmt"
	"io"
	"os"

	"git.grey.ooo/Grey.ooo/agent-standards/tools/agent-tools/pkg/prose"
	"git.grey.ooo/Grey.ooo/agent-standards/tools/vale/styles"
)

// The exit codes of the pack. See docs/Topics/Forgejo-Scripts.md.
const (
	exitOK     = 0
	exitFail   = 1
	exitUsage  = 64
	exitLint   = 65
	exitNoTool = 69
)

var version = "dev"

func main() {
	os.Exit(run(os.Args[1:], os.Stdin, os.Stdout, os.Stderr))
}

func run(args []string, stdin io.Reader, stdout, stderr io.Writer) int {
	if len(args) == 0 {
		fmt.Fprintln(stderr, "agent-tools: usage: agent-tools <command>. Commands: lint, version")
		return exitUsage
	}
	switch args[0] {
	case "version":
		fmt.Fprintln(stdout, version)
		return exitOK
	case "lint":
		return lint(args[1:], stdin, stdout, stderr)
	}
	fmt.Fprintf(stderr, "agent-tools: unknown command %q. Commands: lint, version\n", args[0])
	return exitUsage
}

// lint reads a text from a file, from stdin, or from the argument itself, as lint-prose.sh does,
// and prints each finding.
//
//	agent-tools lint path/to/draft.md
//	agent-tools lint < draft.md
//	agent-tools lint "Fixes the thing, see #42"
func lint(args []string, stdin io.Reader, stdout, stderr io.Writer) int {
	var text string
	switch {
	case len(args) == 0 || args[0] == "-":
		b, err := io.ReadAll(stdin)
		if err != nil {
			fmt.Fprintf(stderr, "lint-prose: cannot read stdin: %v\n", err)
			return exitNoTool
		}
		text = string(b)
	case len(args) > 1:
		fmt.Fprintln(stderr, "agent-tools: usage: agent-tools lint [file | - | text]")
		return exitUsage
	default:
		if b, err := os.ReadFile(args[0]); err == nil {
			text = string(b)
		} else {
			text = args[0]
		}
	}
	if text == "" {
		fmt.Fprintln(stderr, "lint-prose: no input")
		return exitNoTool
	}
	l, err := prose.New(styles.FS, prose.DefaultStyles)
	if err != nil {
		fmt.Fprintf(stderr, "lint-prose: the rules can't load: %v\n", err)
		return exitNoTool
	}
	findings := l.Lint(text)
	if len(findings) == 0 {
		fmt.Fprintln(stdout, "lint-prose: clean — no findings.")
		return exitOK
	}
	for _, f := range findings {
		fmt.Fprintf(stdout, "line %d: %s\n  > %s\n\n", f.Line, f.Message, f.Match)
	}
	fmt.Fprintf(stderr, "lint-prose: %d finding(s) above — every one blocks. Fix each one before posting, or\n", len(findings))
	fmt.Fprintln(stderr, "have a specific, statable reason it's a deliberate house-style choice.")
	return exitLint
}
