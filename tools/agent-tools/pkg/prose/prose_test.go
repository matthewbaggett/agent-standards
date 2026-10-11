package prose

import (
	"math"
	"strings"
	"testing"
	"testing/fstest"

	"git.grey.ooo/Grey.ooo/agent-standards/tools/vale/styles"
)

func TestExpr(t *testing.T) {
	vars := map[string]float64{"a": 6, "b": 3, "words": 10}
	cases := []struct {
		src  string
		want float64
	}{
		{"1 + 2 * 3", 7},
		{"(1 + 2) * 3", 9},
		{"a / b", 2},
		{"a - b - 1", 2},
		{"-a + 10", 4},
		{"206.835 - (1.015 * (words / 2)) - 84.6", 206.835 - 5.075 - 84.6},
		{"math.sqrt((a * 6.0) / b) + 1", math.Sqrt(12) + 1},
	}
	for _, c := range cases {
		e, err := parseExpr(c.src)
		if err != nil {
			t.Fatalf("%q: %v", c.src, err)
		}
		got, err := e(vars)
		if err != nil || math.Abs(got-c.want) > 1e-9 {
			t.Errorf("%q = %v, %v. Want %v", c.src, got, err, c.want)
		}
	}
	for _, bad := range []string{"", "1 +", "(1", "1 )", "x $ 2", "math.sqrt 4"} {
		if _, err := parseExpr(bad); err == nil {
			t.Errorf("%q should not parse", bad)
		}
	}
	e, _ := parseExpr("nope + 1")
	if _, err := e(vars); err == nil {
		t.Error("an unknown name should fail")
	}
}

func TestCondition(t *testing.T) {
	op, th, err := parseCondition("> 8")
	if err != nil || op != ">" || th != 8 {
		t.Fatalf("got %q %v %v", op, th, err)
	}
	if !compare(8.5, op, th) || compare(8, op, th) {
		t.Error("the comparison is wrong")
	}
	if _, _, err := parseCondition("about 8"); err == nil {
		t.Error("a word is no comparison")
	}
}

func TestParseBlocks(t *testing.T) {
	src := "---\ntitle: A title\nlist:\n  - skipped\n---\n" +
		"# Heading *one*\n\n" +
		"Plain `code` and &mdash; text\ncontinues here.\n\n" +
		"- item with <https://example.com/x> link\n\n" +
		"| a | b |\n|---|---|\n| cell | two |\n\n" +
		"```\nfenced\n```\n\n" +
		"![alt text](pic.png)\n"
	doc := parse(src)

	var got []string
	for _, b := range doc.blocks {
		got = append(got, b.kind+":"+b.text)
	}
	want := []string{
		"meta:A title",
		"heading:Heading one",
		"paragraph:Plain **** and — text\ncontinues here.",
		"list:item with " + strings.Repeat("*", 21) + " link",
		"cell:a", "cell:b", "cell:cell", "cell:two",
		"alt:alt text",
	}
	if strings.Join(got, "|") != strings.Join(want, "|") {
		t.Fatalf("blocks:\n got %q\nwant %q", got, want)
	}

	// The lines are the lines of the source, front matter included.
	lines := map[string]int{}
	for _, b := range doc.blocks {
		lines[b.kind+":"+b.text] = b.lines[0]
	}
	for text, line := range map[string]int{
		"meta:A title": 2, "heading:Heading one": 6, "paragraph:Plain **** and — text\ncontinues here.": 8,
	} {
		if lines[text] != line {
			t.Errorf("%q is on line %d. Want %d", text, lines[text], line)
		}
	}
	// A second line of a paragraph keeps its own line number.
	para := doc.blocks[2]
	if l, _ := para.pos(strings.Index(para.text, "continues")); l != 9 {
		t.Errorf("the second line of the paragraph is on line %d. Want 9", l)
	}
	// The summary holds paragraphs and list items. It leaves out headings, cells, and alt text.
	if strings.Contains(doc.summary, "Heading") || strings.Contains(doc.summary, "cell") || strings.Contains(doc.summary, "alt text") {
		t.Errorf("the summary has too much: %q", doc.summary)
	}
	if !strings.Contains(doc.summary, "Plain") || !strings.Contains(doc.summary, "item with") {
		t.Errorf("the summary has too little: %q", doc.summary)
	}
}

func TestParseHTMLBlock(t *testing.T) {
	doc := parse("<div>\n  <p>First <b>bold</b> text.</p>\n  <pre>skipped</pre>\n  <h2>Title here</h2>\n</div>\n")
	var got []string
	for _, b := range doc.blocks {
		got = append(got, b.kind+":"+b.text)
	}
	want := "paragraph:First bold text.|heading:Title here"
	if strings.Join(got, "|") != want {
		t.Errorf("got %q. Want %q", got, want)
	}
	if doc.blocks[0].lines[0] != 2 {
		t.Errorf("the first paragraph is on line %d. Want 2", doc.blocks[0].lines[0])
	}
}

func newTest(t *testing.T) *Linter {
	t.Helper()
	l, err := New(styles.FS, DefaultStyles)
	if err != nil {
		t.Fatal(err)
	}
	return l
}

func TestLintFindsWords(t *testing.T) {
	l := newTest(t)
	got := l.Lint("A clean line.\n\nWe utilize it in order to test.\n")
	checks := map[string]int{}
	for _, f := range got {
		checks[f.Check]++
		if f.Line != 3 && !strings.HasPrefix(f.Check, "Readability.") {
			t.Errorf("%s is on line %d. Want 3", f.Check, f.Line)
		}
	}
	for _, name := range []string{"ASD-STE100.WordsToAvoid", "Microsoft.Wordiness"} {
		if checks[name] == 0 {
			t.Errorf("no finding of %s in %v", name, checks)
		}
	}
	// The message says the matched text and the suggestion.
	for _, f := range got {
		if f.Check == "ASD-STE100.WordsToAvoid" && f.Match == "utilize" {
			if f.Message != "ASD-STE100 avoids 'utilize' — use 'use' instead" {
				t.Errorf("the message is %q", f.Message)
			}
		}
	}
}

func TestLintSkipsCode(t *testing.T) {
	l := newTest(t)
	for _, src := range []string{
		"A clean line with `utilize` in code.\n",
		"```\nutilize in order to\n```\n",
		"A clean line, see <https://example.com/utilize> now.\n",
		"A clean [https://example.com/utilize](https://example.com/utilize) line.\n",
	} {
		for _, f := range l.Lint(src) {
			if !strings.HasPrefix(f.Check, "Readability.") {
				t.Errorf("%q: unexpected %s %q", src, f.Check, f.Match)
			}
		}
	}
}

func TestLintScopes(t *testing.T) {
	l := newTest(t)
	// A rule of heading scope reads headings only.
	got := l.Lint("# Hello World Now\n\nHello World Now.\n")
	n := 0
	for _, f := range got {
		if f.Check == "Microsoft.Headings" {
			n++
			if f.Line != 1 {
				t.Errorf("the heading finding is on line %d", f.Line)
			}
		}
	}
	if n != 1 {
		t.Errorf("want one finding of Microsoft.Headings, got %d", n)
	}
	// A rule of sentence scope reads each sentence: this one has a semicolon in a table cell.
	found := false
	for _, f := range l.Lint("| a |\n|---|\n| one; two |\n") {
		if f.Check == "Microsoft.Semicolon" {
			found = true
		}
	}
	if !found {
		t.Error("a semicolon in a cell should be found")
	}
}

func TestLintAcronymDefinitions(t *testing.T) {
	l := newTest(t)
	var lines []int
	for _, f := range l.Lint("The World Health Organization (WHO) sets rules.\n\nWHO is defined. The FBI isn't.\n") {
		if f.Check == "Microsoft.Acronyms" {
			lines = append(lines, f.Line)
			if f.Match != "FBI" {
				t.Errorf("flagged %q. Want FBI", f.Match)
			}
		}
	}
	if len(lines) != 1 || lines[0] != 3 {
		t.Errorf("the acronym findings are on lines %v. Want [3]", lines)
	}
}

func TestLintFrontMatterDedup(t *testing.T) {
	l := newTest(t)
	src := "---\ntitle: Utilize this\ndescription: Utilize that\nname: obtain\n---\n\nBody.\n"
	var matches []string
	for _, f := range l.Lint(src) {
		if f.Check == "ASD-STE100.WordsToAvoid" {
			matches = append(matches, f.Match)
		}
	}
	// Two values hold the same match, and Vale gives one finding for them.
	if strings.Join(matches, ",") != "Utilize,obtain" {
		t.Errorf("got %v", matches)
	}
}

func TestLoadRulesRefusesWhatItCannotRun(t *testing.T) {
	cases := map[string]string{
		"an unknown rule kind": "extends: script\nmessage: x\nscope: text\n",
		"an unknown key":       "extends: existence\nmessage: x\ntokens: [a]\nnoise: true\n",
		"a bad pattern":        "extends: existence\nmessage: x\ntokens: ['(']\n",
		"a bad formula":        "extends: metric\nmessage: x\nformula: 'words +'\ncondition: '> 1'\n",
	}
	for name, body := range cases {
		fsys := fstest.MapFS{"S/R.yml": {Data: []byte(body)}}
		if _, err := New(fsys, []string{"S"}); err == nil {
			t.Errorf("%s: the loader should fail", name)
		}
	}
	if _, err := New(fstest.MapFS{}, []string{"Missing"}); err == nil {
		t.Error("a missing style should fail")
	}
}

func TestSubstitutionOptionsAndMessage(t *testing.T) {
	fsys := fstest.MapFS{"S/Swap.yml": {Data: []byte(
		"extends: substitution\nmessage: \"Use '%s' instead of '%s'.\"\nlevel: error\nignorecase: true\n" +
			"action:\n  name: replace\nswap:\n  are not: aren't\n  utilize: use|apply\n")}}
	l, err := New(fsys, []string{"S"})
	if err != nil {
		t.Fatal(err)
	}
	got := l.Lint("They Are Not here, and we utilize it.\n")
	if len(got) != 2 {
		t.Fatalf("want 2 findings, got %v", got)
	}
	if got[0].Message != "Use 'aren't' instead of 'Are Not'." {
		t.Errorf("message 1: %q", got[0].Message)
	}
	if got[1].Message != "Use 'use' or 'apply' instead of 'utilize'." {
		t.Errorf("message 2: %q", got[1].Message)
	}
}

func TestCounts(t *testing.T) {
	c := Counts("The cat sat on the mat. It was a good cat.\n")
	if c["words"] != 11 || c["sentences"] != 2 {
		t.Errorf("got %v", c)
	}
}
