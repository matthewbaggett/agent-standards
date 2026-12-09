package prose_test

import (
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"testing"

	"git.grey.ooo/Grey.ooo/agent-standards/tools/agent-tools/pkg/prose"
	"git.grey.ooo/Grey.ooo/agent-standards/tools/vale/styles"
)

// The oracle test. Real Vale reads a corpus, and so does the Go linter. The two must report the
// same findings: the rule, the line, the matched text, and the message.
//
// The test skips when `vale` is missing, unless the REQUIRE_VALE variable holds a value. CI gives it one. It skips with
// -short too.
//
//	ORACLE_FILES=docs/Topics/VCS.md go test ./agent-tools/pkg/prose -run Oracle -v

func repoRoot(t *testing.T) string {
	t.Helper()
	_, file, _, _ := runtime.Caller(0)
	// tools/agent-tools/pkg/prose/oracle_test.go -> the repo root is four folders up.
	return filepath.Clean(filepath.Join(filepath.Dir(file), "..", "..", "..", ".."))
}

type valeAlert struct {
	Check   string
	Line    int
	Match   string
	Message string
}

func corpus(t *testing.T, root string) []string {
	t.Helper()
	if only := os.Getenv("ORACLE_FILES"); only != "" {
		return strings.Split(only, ",")
	}
	if dir := os.Getenv("ORACLE_DIR"); dir != "" {
		var files []string
		_ = filepath.WalkDir(dir, func(p string, d os.DirEntry, err error) error {
			if err == nil && !d.IsDir() && strings.HasSuffix(p, ".md") &&
				!strings.Contains(p, "testdata") && !strings.Contains(p, "fixtures") {
				files = append(files, p)
			}
			return nil
		})
		sort.Strings(files)
		if n := os.Getenv("ORACLE_STRIDE"); n != "" {
			var stride int
			fmt.Sscan(n, &stride)
			if stride > 1 {
				var kept []string
				for i, f := range files {
					if i%stride == 0 {
						kept = append(kept, f)
					}
				}
				files = kept
			}
		}
		if n := os.Getenv("ORACLE_LIMIT"); n != "" {
			var lim int
			fmt.Sscan(n, &lim)
			if lim > 0 && len(files) > lim {
				files = files[:lim]
			}
		}
		return files
	}
	out, err := exec.Command("git", "-C", root, "ls-files", "*.md").Output()
	if err != nil {
		t.Fatalf("git ls-files: %v", err)
	}
	// The fixtures end in .md.txt, so that the lint of the repo doesn't read them. The test
	// copies each to a file that ends in .md.
	var files []string
	fixtures, _ := filepath.Glob(filepath.Join(root, "tools", "agent-tools", "pkg", "prose", "testdata", "*.md.txt"))
	tmp := t.TempDir()
	for _, f := range fixtures {
		data, err := os.ReadFile(f)
		if err != nil {
			t.Fatal(err)
		}
		dst := filepath.Join(tmp, strings.TrimSuffix(filepath.Base(f), ".txt"))
		if err := os.WriteFile(dst, data, 0o600); err != nil {
			t.Fatal(err)
		}
		files = append(files, dst)
	}
	for _, f := range strings.Fields(string(out)) {
		// A vendored style carries its own docs.
		if strings.HasPrefix(f, "tools/vale/styles/") || strings.HasPrefix(f, "tools/alex/") {
			continue
		}
		files = append(files, f)
	}
	return files
}

func runVale(t *testing.T, root string, files []string) map[string][]valeAlert {
	t.Helper()
	ini := filepath.Join(t.TempDir(), ".vale.ini")
	cfg := fmt.Sprintf("StylesPath = %s\n[*.md]\nBasedOnStyles = %s\n",
		filepath.Join(root, "tools", "vale", "styles"), strings.Join(prose.DefaultStyles, ", "))
	if err := os.WriteFile(ini, []byte(cfg), 0o600); err != nil {
		t.Fatal(err)
	}
	args := append([]string{"--config", ini, "--output=JSON"}, files...)
	cmd := exec.Command("vale", args...)
	cmd.Dir = root
	// Vale exits non-zero when it finds anything. That's its normal answer.
	out, _ := cmd.Output()
	got := map[string][]valeAlert{}
	if err := json.Unmarshal(out, &got); err != nil {
		t.Fatalf("vale output isn't JSON: %v\n%s", err, out)
	}
	return got
}

// knownDifferences are findings where the Go linter and Vale disagree, and the reason. Each key is
// file|check|line. The test fails on a difference that isn't here, and on an entry that no
// difference matches any more, so the list can only shrink or grow on purpose.
//
// Every entry is a place where Vale drops a finding that its own rule would give. It finds a match
// in the block text, then looks for the match in the source, and some shapes of markup around the
// match make the search fail. The Go linter keeps the finding.
var knownDifferences = map[string]string{
	"skills/ask-me-questions/SKILL.md|Microsoft.QuestionMarks|202": "a question mark ends a strong span",
	"skills/ask-me-questions/SKILL.md|Microsoft.QuestionMarks|260": "a question mark ends a strong span",
	"skills/ask-me-questions/SKILL.md|Microsoft.QuestionMarks|261": "a question mark ends a strong span",
	"skills/ask-me-questions/SKILL.md|Microsoft.QuestionMarks|263": "a question mark ends a strong span",
	"skills/ask-me-questions/SKILL.md|Microsoft.QuestionMarks|265": "a question mark ends a strong span",
	"skills/triage-loop/ROUND.md|Microsoft.QuestionMarks|589":      "a question mark ends a strong span",
	"skills/triage-loop/SKILL.md|Microsoft.QuestionMarks|362":      "a question mark ends a strong span",
	"skills/resolve-pr-conflicts/SKILL.md|Microsoft.Passive|670":   "a match that crosses a line break in a list item",
	"skills/triage-loop/ROUND.md|Microsoft.Passive|661":            "a match that crosses a line break in a list item",
	"skills/file-an-issue/SKILL.md|Microsoft.Quotes|323":           "a match that crosses a line break in a list item",
	"skills/triage-loop/SKILL.md|ASD-STE100.NoContractions|1559":   "a match inside a table cell",
	"skills/daily-qc/SKILL.md|ASD-STE100.NoContractions|3":         "the same match twice in one front matter value",
}

func key(a valeAlert) string {
	return fmt.Sprintf("%s|%d|%q|%s", a.Check, a.Line, a.Match, a.Message)
}

func TestOracle(t *testing.T) {
	if testing.Short() {
		t.Skip("the oracle reads the whole repo. Skipped with -short")
	}
	if _, err := exec.LookPath("vale"); err != nil {
		if os.Getenv("REQUIRE_VALE") != "" {
			t.Fatal("vale isn't installed, and REQUIRE_VALE is set")
		}
		t.Skip("vale isn't installed")
	}
	root := repoRoot(t)
	files := corpus(t, root)
	want := runVale(t, root, files)

	l, err := prose.New(styles.FS, prose.DefaultStyles)
	if err != nil {
		t.Fatal(err)
	}

	byRule := map[string]int{}
	seenKnown := map[string]bool{}
	var diffs []string
	total := 0
	for _, f := range files {
		path := f
		if !filepath.IsAbs(path) {
			path = filepath.Join(root, f)
		}
		src, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		have := map[string]int{}
		for _, fd := range l.Lint(string(src)) {
			have[key(valeAlert{fd.Check, fd.Line, fd.Match, fd.Message})]++
		}
		exp := map[string]int{}
		for _, a := range want[f] {
			exp[key(a)]++
			total++
		}
		var keys []string
		for k := range exp {
			keys = append(keys, k)
		}
		for k := range have {
			if _, ok := exp[k]; !ok {
				keys = append(keys, k)
			}
		}
		sort.Strings(keys)
		for _, k := range keys {
			if exp[k] != have[k] {
				rule := strings.SplitN(k, "|", 2)[0]
				side := "missing from the Go linter"
				if have[k] > exp[k] {
					side = "extra in the Go linter"
				}
				parts := strings.SplitN(k, "|", 3)
				id := fmt.Sprintf("%s|%s|%s", f, parts[0], parts[1])
				if _, known := knownDifferences[id]; known {
					seenKnown[id] = true
					continue
				}
				byRule[rule]++
				diffs = append(diffs, fmt.Sprintf("%s: %s (vale %d, go %d): %s", f, side, exp[k], have[k], k))
			}
		}
	}
	if os.Getenv("ORACLE_FILES") == "" && os.Getenv("ORACLE_DIR") == "" {
		for id, why := range knownDifferences {
			if !seenKnown[id] {
				t.Errorf("the known difference %s (%s) no longer happens. Remove it", id, why)
			}
		}
	}
	t.Logf("%d files, %d findings from vale, %d new differences, %d known", len(files), total, len(diffs), len(seenKnown))
	if len(diffs) > 0 {
		var rules []string
		for r, n := range byRule {
			rules = append(rules, fmt.Sprintf("  %4d %s", n, r))
		}
		sort.Strings(rules)
		t.Logf("differences by rule:\n%s", strings.Join(rules, "\n"))
		shown := diffs
		if rule := os.Getenv("ORACLE_RULE"); rule != "" {
			shown = nil
			for _, d := range diffs {
				if strings.Contains(d, rule+"|") {
					shown = append(shown, d)
				}
			}
		}
		limit := 40
		if len(shown) < limit {
			limit = len(shown)
		}
		t.Errorf("the Go linter differs from vale. First %d of %d:\n%s", limit, len(shown), strings.Join(shown[:limit], "\n"))
	}
}

// TestOracleSummary compares what the metrics read. The scores of the readability rules are only
// as exact as the counts under them, so this test asks vale for the counts themselves, with a
// style of metric rules that print one variable each.
func TestOracleSummary(t *testing.T) {
	if testing.Short() {
		t.Skip("the oracle reads the whole repo. Skipped with -short")
	}
	if _, err := exec.LookPath("vale"); err != nil {
		if os.Getenv("REQUIRE_VALE") != "" {
			t.Fatal("vale isn't installed, and REQUIRE_VALE is set")
		}
		t.Skip("vale isn't installed")
	}
	root := repoRoot(t)
	files := corpus(t, root)

	dir := t.TempDir()
	vars := []string{"words", "sentences", "syllables", "characters", "complex_words", "long_words", "polysyllabic_words"}
	if err := os.MkdirAll(filepath.Join(dir, "styles", "Counts"), 0o700); err != nil {
		t.Fatal(err)
	}
	for _, v := range vars {
		rule := fmt.Sprintf("extends: metric\nmessage: \"%s=%%s\"\nlevel: suggestion\nformula: |\n  %s\ncondition: \"> -1\"\n", v, v)
		if err := os.WriteFile(filepath.Join(dir, "styles", "Counts", v+".yml"), []byte(rule), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	ini := filepath.Join(dir, ".vale.ini")
	if err := os.WriteFile(ini, []byte(fmt.Sprintf("StylesPath = %s\n[*.md]\nBasedOnStyles = Counts\n", filepath.Join(dir, "styles"))), 0o600); err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command("vale", append([]string{"--config", ini, "--output=JSON"}, files...)...)
	cmd.Dir = root
	out, _ := cmd.Output()
	got := map[string][]valeAlert{}
	if err := json.Unmarshal(out, &got); err != nil {
		t.Fatalf("vale output isn't JSON: %v", err)
	}

	bad := 0
	for _, f := range files {
		path := f
		if !filepath.IsAbs(path) {
			path = filepath.Join(root, f)
		}
		src, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		want := map[string]string{}
		for _, a := range got[f] {
			if k, v, ok := strings.Cut(a.Message, "="); ok {
				want[k] = v
			}
		}
		have := prose.Counts(string(src))
		var diff []string
		for _, v := range vars {
			w, ok := want[v]
			if !ok {
				w = "0.00"
			}
			if h := fmt.Sprintf("%.2f", have[v]); h != w {
				diff = append(diff, fmt.Sprintf("%s go=%s vale=%s", v, h, w))
			}
		}
		if len(diff) > 0 {
			bad++
			if bad <= 25 {
				t.Errorf("%s: %s", strings.TrimPrefix(f, os.Getenv("HOME")), strings.Join(diff, ", "))
			}
		}
	}
	t.Logf("%d files, %d with different counts", len(files), bad)
}
