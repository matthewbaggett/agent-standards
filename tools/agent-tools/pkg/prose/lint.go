// Package prose is a small linter for prose. It runs the YAML rule files of Vale, in process, on
// Markdown text. It reads six rule kinds: existence, substitution, occurrence, capitalization,
// conditional, and metric. A rule of any other kind makes the loader fail.
package prose

import (
	"github.com/jdkato/prose/v3/summarize"
	"io/fs"
	"regexp"
	"sort"
)

// DefaultStyles are the styles that the Markdown section of .vale.ini names.
var DefaultStyles = []string{"ASD-STE100", "Microsoft", "Readability"}

// Linter holds the compiled rules of some styles.
type Linter struct {
	rules []*rule
}

// New compiles the rules of the given styles from fsys.
func New(fsys fs.FS, styles []string) (*Linter, error) {
	rules, err := loadRules(fsys, styles)
	if err != nil {
		return nil, err
	}
	return &Linter{rules: rules}, nil
}

// applies reports whether a rule reads a block. Scope text and scope sentence read every kind of
// prose. Scope heading reads a heading.
func (r *rule) applies(b *block) bool {
	if len(r.scopes) == 0 {
		return true
	}
	for _, s := range r.scopes {
		switch s {
		case "text", "sentence":
			return true
		case "heading":
			if b.kind == kindHeading {
				return true
			}
		case "paragraph":
			if b.kind == kindParagraph {
				return true
			}
		}
	}
	return false
}

func (r *rule) sentenceScoped() bool {
	for _, s := range r.scopes {
		if s == "sentence" {
			return true
		}
	}
	return false
}

// Lint reads Markdown and returns the findings of every rule, in the order of the text.
func (l *Linter) Lint(src string) []Finding {
	doc := parse(src)
	st := &state{}
	var out []Finding
	seenMeta := map[string]bool{}
	for _, b := range doc.blocks {
		before := len(out)

		var sentences []*block
		for _, r := range l.rules {
			if _, ok := r.run.(*metric); ok || !r.applies(b) {
				continue
			}
			if r.sentenceScoped() {
				// A value of the front matter has text scope, never sentence scope.
				if b.kind == kindMeta {
					continue
				}
				if sentences == nil {
					sentences = b.sentences()
				}
				for _, s := range sentences {
					out = append(out, r.run.check(s, st)...)
				}
				continue
			}
			out = append(out, r.run.check(b, st)...)
		}
		// Vale reads each value of the front matter by searching for its text, so two values that
		// hold the same match give one finding.
		if b.kind == kindMeta {
			kept := out[:before]
			for _, f := range out[before:] {
				if k := f.Check + "|" + f.Match; !seenMeta[k] {
					seenMeta[k] = true
					kept = append(kept, f)
				}
			}
			out = kept
		}
	}
	for _, r := range l.rules {
		if m, ok := r.run.(*metric); ok {
			out = append(out, m.checkSummary(doc.summary)...)
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].Line != out[j].Line {
			return out[i].Line < out[j].Line
		}
		return out[i].Col < out[j].Col
	})
	return out
}

func regexpMust(expr string) *regexp.Regexp { return regexp.MustCompile(expr) }

// Counts returns the numbers that the readability metrics read for a Markdown text. The tests
// use it to check the summary against Vale.
func Counts(src string) map[string]float64 {
	d := summarize.NewDocument(parse(src).summary)
	return map[string]float64{
		"words": d.NumWords, "sentences": d.NumSentences, "syllables": d.NumSyllables,
		"characters": d.NumCharacters, "complex_words": d.NumComplexWords, "long_words": d.NumLongWords,
		"polysyllabic_words": d.NumPolysylWords,
	}
}
