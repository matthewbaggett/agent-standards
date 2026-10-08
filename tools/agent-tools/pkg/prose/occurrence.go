package prose

import "strings"

// occurrence flags a block that holds too many or too few matches of a token. The one rule that
// uses it counts the words of a sentence.
type occurrence struct {
	name    string
	rf      ruleFile
	pattern *regex
}

func newOccurrence(name string, rf ruleFile) (checker, error) {
	expr := ""
	if rf.Ignorecase {
		expr += ignoreCase
	}
	expr += `(?:` + rf.Token + `)`
	re, err := compile(expr)
	if err != nil {
		return nil, err
	}
	return &occurrence{name: name, rf: rf, pattern: re}, nil
}

func (o *occurrence) check(b *block, _ *state) []Finding {
	locs := o.pattern.all(b.text)
	n := len(locs)
	if !((o.rf.Max > 0 && n > o.rf.Max) || (o.rf.Min > 0 && n < o.rf.Min)) {
		return nil
	}
	// The first match that is not code. A match of mask characters is code.
	for _, m := range locs {
		if strings.TrimSpace(m.text) == "" || isCode(m.text) {
			continue
		}
		return []Finding{finding(o.name, o.rf, b, m.lo, m.hi, condSprintf(o.rf.Message, n))}
	}
	return nil
}
