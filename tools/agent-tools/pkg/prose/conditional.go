package prose

import "strings"

// conditional says that the match of one pattern needs a match of another. The rule of acronyms
// uses it: an acronym needs a definition, such as "World Health Organization (WHO)".
type conditional struct {
	name           string
	rf             ruleFile
	first, second  *regex
	except         *regex
	phrases        *regex
	secondHasGroup bool
}

func newConditional(name string, rf ruleFile) (checker, error) {
	c := &conditional{name: name, rf: rf, secondHasGroup: hasCaptureGroup(rf.Second)}
	var err error
	if c.except, err = exceptionRe(rf.Exceptions); err != nil {
		return nil, err
	}
	c.phrases = phraseRe(rf.Exceptions)
	if c.second, err = compile(rf.Second); err != nil {
		return nil, err
	}
	if c.first, err = compile(rf.First); err != nil {
		return nil, err
	}
	return c, nil
}

// hasCaptureGroup reports whether a pattern holds a capturing group: an unescaped paren that
// doesn't open a (?...) group, or that opens a named one.
func hasCaptureGroup(p string) bool {
	inClass := false
	for i := 0; i < len(p); i++ {
		switch p[i] {
		case '\\':
			i++
		case '[':
			inClass = true
		case ']':
			inClass = false
		case '(':
			if inClass {
				continue
			}
			if i+1 < len(p) && p[i+1] == '?' {
				rest := p[i+2:]
				if strings.HasPrefix(rest, "P<") {
					return true
				}
				if strings.HasPrefix(rest, "<") && !strings.HasPrefix(rest, "<=") && !strings.HasPrefix(rest, "<!") {
					return true
				}
				continue
			}
			return true
		}
	}
	return false
}

func (c *conditional) check(b *block, st *state) []Finding {
	if len(c.first.all(b.text)) == 0 {
		return nil
	}
	if !c.secondHasGroup {
		// A plain presence check: if the first pattern appears, the second must appear too.
		if c.second.matches(b.text) {
			return nil
		}
		return c.flag(b, st, false)
	}
	for _, m := range c.second.all(b.text) {
		for _, g := range m.groups[1:] {
			if g.ok && g.text != "" {
				st.sequences = append(st.sequences, g.text)
			}
		}
	}
	return c.flag(b, st, true)
}

func (c *conditional) flag(b *block, st *state, useSequences bool) []Finding {
	var out []Finding
	for _, m := range c.first.all(b.text) {
		if useSequences && inSlice(m.text, st.sequences) {
			continue
		}
		if c.except.matches(m.text) || withinPhrase(c.phrases, b.text, m.lo, m.hi) {
			continue
		}
		out = append(out, finding(c.name, c.rf, b, m.lo, m.hi, formatMessage(c.rf.Message, flat(m.text))))
	}
	return out
}

func inSlice(a string, s []string) bool {
	for _, b := range s {
		if a == b {
			return true
		}
	}
	return false
}
