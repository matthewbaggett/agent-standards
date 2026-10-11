package prose

import (
	"fmt"
	"regexp"
	"sort"
	"strings"
	"unicode"
)

// substitution flags a match and suggests the replacement that the swap table names.
type substitution struct {
	name    string
	rf      ruleFile
	pattern *regex
	repl    []string // replacement of each term, in the order of the terms
	terms   []string // the key of each term
	except  *regex
	phrases *regex
}

var hasIndex = regexp.MustCompile(`\$\d+`)

func newSubstitution(name string, rf ruleFile) (checker, error) {
	s := &substitution{name: name, rf: rf}
	var err error
	if s.except, err = exceptionRe(rf.Exceptions); err != nil {
		return nil, err
	}
	s.phrases = phraseRe(rf.Exceptions)

	for k := range rf.Swap {
		s.terms = append(s.terms, k)
	}
	sort.SliceStable(s.terms, func(p, q int) bool {
		if len(s.terms[p]) != len(s.terms[q]) {
			return len(s.terms[p]) > len(s.terms[q])
		}
		return s.terms[p] < s.terms[q]
	})

	var tokens []string
	for _, term := range s.terms {
		repl := fmt.Sprint(rf.Swap[term])
		expr := term
		opens := strings.Count(expr, "(")
		if opens != strings.Count(expr, "(?")+strings.Count(expr, `\(`) {
			expr = convertCaptureGroups(expr)
		}
		tokens = append(tokens, "("+expr+")")
		s.repl = append(s.repl, repl)
	}
	format := makeRegexp(rf.Ignorecase, !rf.Nonword, "", true)
	expr := fmt.Sprintf(format, strings.Join(tokens, "|"))
	if s.pattern, err = compile(expr); err != nil {
		return nil, err
	}
	return s, nil
}

// convertCaptureGroups makes each capturing group of a term a non-capturing one, so that the
// group numbers of the joined pattern stay one for each term.
func convertCaptureGroups(expr string) string {
	var sb strings.Builder
	for i := 0; i < len(expr); i++ {
		c := expr[i]
		if c == '\\' && i+1 < len(expr) {
			sb.WriteByte(c)
			sb.WriteByte(expr[i+1])
			i++
			continue
		}
		if c == '(' && (i+1 >= len(expr) || expr[i+1] != '?') {
			sb.WriteString("(?:")
			continue
		}
		sb.WriteByte(c)
	}
	return sb.String()
}

// options splits a swap value at each pipe that has no backslash before it.
func options(match string) []string {
	var opts []string
	start := 0
	for i := 0; i < len(match); i++ {
		if match[i] == '\\' {
			i++
			continue
		}
		if match[i] == '|' {
			opts = append(opts, match[start:i])
			start = i + 1
		}
	}
	opts = append(opts, match[start:])
	var out []string
	for _, o := range opts {
		if o != "" {
			out = append(out, strings.ReplaceAll(o, `\|`, `|`))
		}
	}
	return out
}

// convertMessage drops the quotes around the first verb of a message that has two quoted verbs,
// because the suggestion list is already quoted.
func convertMessage(s string) string {
	for _, spec := range []string{"'%s'", "\"%s\""} {
		if strings.Count(s, spec) == 2 {
			s = strings.Replace(s, spec, "%s", 1)
		}
	}
	return s
}

func (s *substitution) check(b *block, _ *state) []Finding {
	var out []Finding
	isReplace := s.rf.Action.Name == "replace"
	for _, m := range s.pattern.all(b.text) {
		for idx := 1; idx < len(m.groups); idx++ {
			g := m.groups[idx]
			if !g.ok {
				continue
			}
			observed := g.text
			expected := s.repl[idx-1]
			if hasIndex.MatchString(expected) {
				msg := s.terms[idx-1]
				if s.rf.Ignorecase {
					msg = ignoreCase + msg
				}
				if re, err := compile(msg); err == nil {
					if r, err := re.re.Replace(observed, expected, -1, -1); err == nil {
						expected = r
					}
				}
			}
			var same bool
			if isReplace {
				for _, o := range options(expected) {
					if o == observed {
						same = true
					}
				}
			} else {
				same = matchToken(expected, observed)
			}
			if same || s.except.matches(observed) || withinPhrase(s.phrases, b.text, g.lo, g.hi) {
				break
			}
			msg := s.rf.Message
			if isReplace && len(s.rf.Action.Params) == 0 {
				expected = toSentence(options(expected), "or")
				msg = convertMessage(msg)
			}
			out = append(out, finding(s.name, s.rf, b, g.lo, g.hi, formatMessage(msg, expected, flat(observed))))
			break
		}
	}
	return out
}

// matchToken reports whether an observed word is an acceptable form of the expected pattern.
func matchToken(expected, observed string) bool {
	re, err := compile("^(?:" + expected + ")$")
	if isPhrase(expected) || err != nil {
		return expected == observed
	}
	return re.matches(observed)
}

// isPhrase reports whether s holds only letters, digits, spaces, and hyphens: text that can't be a
// pattern.
func isPhrase(s string) bool {
	for _, r := range s {
		if !unicode.IsLetter(r) && !unicode.IsDigit(r) && r != ' ' && r != '-' {
			return false
		}
	}
	return true
}
