package prose

import (
	"time"

	"github.com/dlclark/regexp2/v2"
)

// regex wraps regexp2 in the same mode that Vale uses: RE2 compatible, with lookaround. Go's own
// regexp can't run a lookaround, and 41 patterns of the rule files use one.
type regex struct {
	re  *regexp2.Regexp
	src string
}

// group is one capture of a match. ok is false when the group took no part in the match.
type group struct {
	lo, hi int
	text   string
	ok     bool
}

// found is one match. lo and hi are rune offsets. groups[0] is the whole match.
type found struct {
	lo, hi int
	text   string
	groups []group
}

func compile(expr string) (*regex, error) {
	re, err := regexp2.Compile(expr, regexp2.RE2)
	if err != nil {
		return nil, err
	}
	re.MatchTimeout = 5 * time.Second
	return &regex{re: re, src: expr}, nil
}

// all returns every match of s, in order, with its groups.
func (r *regex) all(s string) []found {
	var out []found
	m, err := r.re.FindStringMatch(s)
	for err == nil && m != nil {
		f := found{lo: m.RuneIndex, hi: m.RuneIndex + m.RuneLength, text: m.String()}
		for _, g := range m.Groups() {
			if len(g.Captures) == 0 {
				f.groups = append(f.groups, group{})
				continue
			}
			f.groups = append(f.groups, group{lo: g.RuneIndex, hi: g.RuneIndex + g.RuneLength, text: g.String(), ok: true})
		}
		out = append(out, f)
		m, err = r.re.FindNextMatch(m)
	}
	return out
}

// matches reports whether the pattern matches anywhere in s.
func (r *regex) matches(s string) bool {
	if r == nil || r.src == "" {
		return false
	}
	ok, err := r.re.MatchString(s)
	return err == nil && ok
}
