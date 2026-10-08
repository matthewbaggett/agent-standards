package prose

import (
	"strings"

	"github.com/jdkato/prose/v3/strcase"
)

// capitalization flags a block whose words don't follow a case style.
type capitalization struct {
	name   string
	rf     ruleFile
	except *regex
	conv   func(s string) (expected string, ok bool)
}

var reNumberList = regexpMust(`\d+\.`)

func newCapitalization(name string, rf ruleFile) (checker, error) {
	c := &capitalization{name: name, rf: rf}
	var err error
	if c.except, err = exceptionRe(rf.Exceptions); err != nil {
		return nil, err
	}
	// Vale hands the case converters the exceptions after it has turned them into patterns, so
	// a converter never knows an exception by its name. This port keeps that, because the
	// findings must agree.
	vocab := exceptionPatterns(rf.Exceptions)
	threshold := rf.Threshold
	if threshold == 0 {
		threshold = 0.8
	}
	switch rf.Match {
	case "$title":
		style := strcase.APStyle
		if rf.Style == "Chicago" {
			style = strcase.ChicagoStyle
		}
		tc := strcase.NewTitleConverter(style, strcase.UsingVocab(vocab), strcase.UsingPrefix(rf.Prefix))
		c.conv = func(s string) (string, bool) { return c.title(s, tc, threshold) }
	case "$sentence":
		sc := strcase.NewSentenceConverter(
			strcase.UsingVocab(vocab),
			strcase.UsingPrefix(rf.Prefix),
			strcase.UsingIndicator(func(word string, idx int) bool {
				if hasAnySuffix(word, rf.Indicators) {
					return true
				}
				return idx == 0 && reNumberList.MatchString(word)
			}),
		)
		c.conv = func(s string) (string, bool) { return c.sentence(s, sc, threshold) }
	case "$lower":
		c.conv = func(s string) (string, bool) {
			e := strings.ToLower(s)
			return e, s == e || c.except.matches(s)
		}
	case "$upper":
		c.conv = func(s string) (string, bool) {
			e := strings.ToUpper(s)
			return e, s == e || c.except.matches(s)
		}
	default:
		re, err := compile(rf.Match)
		if err != nil {
			return nil, err
		}
		c.conv = func(s string) (string, bool) { return re.src, re.matches(s) || c.except.matches(s) }
	}
	return c, nil
}

func hasAnySuffix(s string, suffixes []string) bool {
	for _, suf := range suffixes {
		if len(s) > len(suf) && strings.HasSuffix(s, suf) {
			return true
		}
	}
	return false
}

// words splits text in the way that the capitalization checks do: an exception first, then a run
// that starts with a letter or digit.
func (c *capitalization) words(s string) []string {
	expr := `[\p{N}\p{L}*]+[^\s]*`
	if c.except != nil && c.except.src != "" {
		expr = c.except.src + "|" + expr
	}
	re, err := compile(expr)
	if err != nil {
		return nil
	}
	var out []string
	for _, m := range re.all(s) {
		out = append(out, m.text)
	}
	return out
}

func (c *capitalization) title(s string, tc *strcase.TitleConverter, threshold float64) (string, bool) {
	var count, words float64
	expected := tc.Convert(s)
	expectedTokens := c.words(expected)
	for i, w := range c.words(s) {
		switch {
		case i >= len(expectedTokens):
			count++
		case w == expectedTokens[i] || c.except.matches(w):
			count++
		case w == strings.ToUpper(w):
			count++
		}
		words++
	}
	return expected, (count / words) >= threshold
}

func (c *capitalization) sentence(s string, sc *strcase.SentenceConverter, threshold float64) (string, bool) {
	var count, words float64
	expected := sc.Convert(s)
	expectedTokens := c.words(expected)
	for i, w := range c.words(s) {
		switch {
		case i >= len(expectedTokens):
			count++
		case w == expectedTokens[i] || c.except.matches(w):
			count++
		case i == 0 && w != strings.Title(strings.ToLower(w)): //nolint:staticcheck
			return expected, false
		}
		words++
	}
	return expected, (count / words) >= threshold
}

func (c *capitalization) check(b *block, _ *state) []Finding {
	expected, ok := c.conv(b.text)
	if ok {
		return nil
	}
	return []Finding{finding(c.name, c.rf, b, 0, len(b.runes), formatMessage(c.rf.Message, b.text, expected))}
}
