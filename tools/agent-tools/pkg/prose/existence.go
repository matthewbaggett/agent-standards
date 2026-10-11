package prose

import (
	"fmt"
	"strings"
)

// existence flags every match of its tokens.
type existence struct {
	name    string
	rf      ruleFile
	pattern *regex
	except  *regex
	phrases *regex
}

func newExistence(name string, rf ruleFile) (checker, error) {
	e := &existence{name: name, rf: rf}
	var err error
	if e.except, err = exceptionRe(rf.Exceptions); err != nil {
		return nil, err
	}
	e.phrases = phraseRe(rf.Exceptions)

	var tokens []string
	for _, t := range rf.Tokens {
		s := fmt.Sprint(t)
		if strings.TrimSpace(s) != "" {
			tokens = append(tokens, s)
		}
	}
	word := !rf.Nonword && len(rf.Tokens) > 0
	format := makeRegexp(rf.Ignorecase, word, strings.Join(rf.Raw, ""), rf.Append)
	expr := fmt.Sprintf(format, strings.Join(tokens, "|"))
	if e.pattern, err = compile(expr); err != nil {
		return nil, err
	}
	return e, nil
}

func (e *existence) check(b *block, _ *state) []Finding {
	var out []Finding
	for _, m := range e.pattern.all(b.text) {
		observed := strings.TrimSpace(m.text)
		if e.except.matches(observed) || withinPhrase(e.phrases, b.text, m.lo, m.hi) {
			continue
		}
		out = append(out, finding(e.name, e.rf, b, m.lo, m.hi, formatMessage(e.rf.Message, flat(m.text))))
	}
	return out
}
