package prose

import (
	"fmt"
	"regexp"
	"sort"
	"strings"
)

// The templates of Vale for turning a list of tokens into one pattern.
const (
	ignoreCase      = `(?i)`
	wordTemplate    = `(?m)\b(?:%s)\b`
	nonwordTemplate = `(?m)(?:%s)`
)

// state is what the rules share while they read one document. A conditional rule keeps the
// definitions that it found in earlier blocks.
type state struct {
	sequences []string
}

var wrapSpace = regexp.MustCompile(`[ \t]+`)

// literalTerm reports whether a term is plain text. A period is allowed, because a name such as
// Node.js holds one and never means "any character".
func literalTerm(term string) bool {
	bare := strings.ReplaceAll(term, ".", "")
	return regexp.QuoteMeta(bare) == bare
}

// termPattern turns an exception into a pattern: a literal term has its periods escaped, and
// whitespace between words matches a line wrap as well as a space.
func termPattern(term string) string {
	if literalTerm(term) {
		term = strings.ReplaceAll(term, ".", `\.`)
	}
	return wrapSpace.ReplaceAllString(term, `\s+`)
}

// makeRegexp builds the format string of a rule: a template, the raw text, and the case flag.
// The caller fills the %s with its tokens.
func makeRegexp(noCase, word bool, raw string, appendRaw bool) string {
	var re string
	if word {
		re = wordTemplate
	} else {
		re = nonwordTemplate
	}
	raw = strings.ReplaceAll(raw, "%", "%%")
	if appendRaw {
		re += raw
	} else {
		re = raw + re
	}
	if noCase {
		re = ignoreCase + re
	}
	return re
}

// exceptionPatterns turns the exceptions of a rule into patterns: the longest first, so that the
// alternation is greedy, and each with its own case flag.
func exceptionPatterns(exceptions []string) []string {
	prev := append([]string{}, exceptions...)
	sort.SliceStable(prev, func(p, q int) bool { return len(prev[p]) > len(prev[q]) })
	for i, term := range prev {
		term = termPattern(term)
		if !strings.HasPrefix(term, "(?i)") {
			term = "(?-i)" + term
		}
		prev[i] = term
	}
	return prev
}

// exceptionRe is the pattern of the exceptions of a rule, or nil when it has none.
func exceptionRe(exceptions []string) (*regex, error) {
	if len(exceptions) == 0 {
		return nil, nil
	}
	prev := exceptionPatterns(exceptions)
	expr := fmt.Sprintf(makeRegexp(false, true, "", true), strings.Join(prev, "|"))
	return compile(expr)
}

// phraseRe matches the exceptions that hold a space, so that a match inside a longer phrase can
// be let through.
func phraseRe(exceptions []string) *regex {
	var phrases []string
	for _, term := range exceptions {
		if strings.ContainsAny(term, " \t") || strings.Contains(term, `\s`) {
			phrases = append(phrases, termPattern(term))
		}
	}
	if len(phrases) == 0 {
		return nil
	}
	re, err := compile(ignoreCase + `\b(?:` + strings.Join(phrases, "|") + `)\b`)
	if err != nil {
		return nil
	}
	return re
}

// withinPhrase reports whether the span lo to hi of text lies inside a phrase match.
func withinPhrase(re *regex, text string, lo, hi int) bool {
	if re == nil {
		return false
	}
	for _, m := range re.all(text) {
		if lo >= m.lo && hi <= m.hi {
			return true
		}
	}
	return false
}

// finding builds a finding from a rune span of a block. The match is the text of the block.
func finding(name string, rf ruleFile, b *block, lo, hi int, message string) Finding {
	line, col := b.pos(lo)
	return Finding{Check: name, Severity: rf.Level, Line: line, Col: col, Message: message, Match: string(b.runes[lo:hi]), Link: rf.Link}
}

var reSpaces = regexp.MustCompile(`\s+`)

// flat reads a run of whitespace, a line break included, as one space. A message shows a match
// that way, though the block text keeps the line break.
func flat(s string) string { return strings.ReplaceAll(strings.ReplaceAll(s, "\r\n", " "), "\n", " ") }

// isCode reports whether a match holds only the mask characters that stand in for code.
func isCode(s string) bool {
	for _, r := range s {
		if r != '*' && r != '@' {
			return false
		}
	}
	return true
}

func capFirst(s string) string {
	if s == "" {
		return s
	}
	return strings.ToUpper(s[:1]) + s[1:]
}

// toSentence joins words as a quoted list: 'a', 'a' or 'b', or 'a', 'b', or 'c'.
func toSentence(words []string, andOrOr string) string {
	l := len(words)
	switch l {
	case 0:
		return ""
	case 1:
		return fmt.Sprintf("'%s'", words[0])
	case 2:
		return fmt.Sprintf("'%s' %s '%s'", words[0], andOrOr, words[1])
	}
	quoted := make([]string, 0, l)
	for _, w := range words {
		quoted = append(quoted, fmt.Sprintf("'%s'", w))
	}
	quoted[l-1] = andOrOr + " " + quoted[l-1]
	return strings.Join(quoted, ", ")
}
