package prose

import (
	"fmt"
	"math"
	"strconv"
	"strings"
	"unicode"

	"github.com/jdkato/prose/v3/summarize"
)

// metric scores the prose of a whole document with a formula, such as the Flesch reading ease,
// and flags the document when the score passes a limit.
type metric struct {
	name      string
	rf        ruleFile
	formula   expr
	op        string
	threshold float64
}

func newMetric(name string, rf ruleFile) (checker, error) {
	f, err := parseExpr(rf.Formula)
	if err != nil {
		return nil, fmt.Errorf("formula: %w", err)
	}
	op, th, err := parseCondition(rf.Condition)
	if err != nil {
		return nil, fmt.Errorf("condition: %w", err)
	}
	return &metric{name: name, rf: rf, formula: f, op: op, threshold: th}, nil
}

// checkSummary runs the metric on the summary text of a document.
func (m *metric) checkSummary(summary string) []Finding {
	doc := summarize.NewDocument(summary)
	if doc.NumWords == 0 {
		return nil
	}
	vars := map[string]float64{
		"words":              doc.NumWords,
		"sentences":          doc.NumSentences,
		"characters":         doc.NumCharacters,
		"syllables":          doc.NumSyllables,
		"complex_words":      doc.NumComplexWords,
		"long_words":         doc.NumLongWords,
		"polysyllabic_words": doc.NumPolysylWords,
	}
	res, err := m.formula(vars)
	if err != nil || math.IsNaN(res) {
		return nil
	}
	// The condition reads the result as it prints, with six decimals.
	rounded, _ := strconv.ParseFloat(fmt.Sprintf("%f", res), 64)
	if !compare(rounded, m.op, m.threshold) {
		return nil
	}
	return []Finding{{
		Check: m.name, Severity: m.rf.Level, Line: 1, Col: 1, Link: m.rf.Link,
		Message: formatMessage(m.rf.Message, fmt.Sprintf("%.2f", res)),
	}}
}

// check is never called for a metric: a metric reads the summary, not a block.
func (m *metric) check(*block, *state) []Finding { return nil }

func compare(v float64, op string, th float64) bool {
	switch op {
	case ">":
		return v > th
	case ">=":
		return v >= th
	case "<":
		return v < th
	case "<=":
		return v <= th
	case "==":
		return v == th
	case "!=":
		return v != th
	}
	return false
}

func parseCondition(c string) (string, float64, error) {
	c = strings.TrimSpace(c)
	for _, op := range []string{">=", "<=", "==", "!=", ">", "<"} {
		if strings.HasPrefix(c, op) {
			th, err := strconv.ParseFloat(strings.TrimSpace(c[len(op):]), 64)
			if err != nil {
				return "", 0, fmt.Errorf("the condition %q isn't a comparison with a number", c)
			}
			return op, th, nil
		}
	}
	return "", 0, fmt.Errorf("the condition %q isn't a comparison", c)
}

// expr is a compiled arithmetic formula.
type expr func(vars map[string]float64) (float64, error)

// parseExpr compiles a formula of numbers, names, + - * /, parentheses, and math.sqrt.
func parseExpr(src string) (expr, error) {
	p := &exprParser{src: src}
	p.next()
	e, err := p.sum()
	if err != nil {
		return nil, err
	}
	if p.tok != "" {
		return nil, fmt.Errorf("unexpected %q", p.tok)
	}
	return e, nil
}

type exprParser struct {
	src string
	pos int
	tok string
}

func (p *exprParser) next() {
	for p.pos < len(p.src) && unicode.IsSpace(rune(p.src[p.pos])) {
		p.pos++
	}
	if p.pos >= len(p.src) {
		p.tok = ""
		return
	}
	start := p.pos
	c := rune(p.src[p.pos])
	switch {
	case unicode.IsDigit(c) || c == '.':
		for p.pos < len(p.src) && (unicode.IsDigit(rune(p.src[p.pos])) || p.src[p.pos] == '.') {
			p.pos++
		}
	case unicode.IsLetter(c) || c == '_':
		for p.pos < len(p.src) && (unicode.IsLetter(rune(p.src[p.pos])) || unicode.IsDigit(rune(p.src[p.pos])) || p.src[p.pos] == '_' || p.src[p.pos] == '.') {
			p.pos++
		}
	default:
		p.pos++
	}
	p.tok = p.src[start:p.pos]
}

func (p *exprParser) sum() (expr, error) {
	left, err := p.product()
	if err != nil {
		return nil, err
	}
	for p.tok == "+" || p.tok == "-" {
		op := p.tok
		p.next()
		right, err := p.product()
		if err != nil {
			return nil, err
		}
		l, r := left, right
		if op == "+" {
			left = func(v map[string]float64) (float64, error) {
				return bin(l, r, v, func(a, b float64) float64 { return a + b })
			}
		} else {
			left = func(v map[string]float64) (float64, error) {
				return bin(l, r, v, func(a, b float64) float64 { return a - b })
			}
		}
	}
	return left, nil
}

func (p *exprParser) product() (expr, error) {
	left, err := p.unary()
	if err != nil {
		return nil, err
	}
	for p.tok == "*" || p.tok == "/" {
		op := p.tok
		p.next()
		right, err := p.unary()
		if err != nil {
			return nil, err
		}
		l, r := left, right
		if op == "*" {
			left = func(v map[string]float64) (float64, error) {
				return bin(l, r, v, func(a, b float64) float64 { return a * b })
			}
		} else {
			left = func(v map[string]float64) (float64, error) {
				return bin(l, r, v, func(a, b float64) float64 { return a / b })
			}
		}
	}
	return left, nil
}

func bin(l, r expr, v map[string]float64, f func(a, b float64) float64) (float64, error) {
	a, err := l(v)
	if err != nil {
		return 0, err
	}
	b, err := r(v)
	if err != nil {
		return 0, err
	}
	return f(a, b), nil
}

func (p *exprParser) unary() (expr, error) {
	if p.tok == "-" {
		p.next()
		e, err := p.unary()
		if err != nil {
			return nil, err
		}
		return func(v map[string]float64) (float64, error) {
			x, err := e(v)
			return -x, err
		}, nil
	}
	return p.atom()
}

func (p *exprParser) atom() (expr, error) {
	tok := p.tok
	switch {
	case tok == "":
		return nil, fmt.Errorf("the formula ends too soon")
	case tok == "(":
		p.next()
		e, err := p.sum()
		if err != nil {
			return nil, err
		}
		if p.tok != ")" {
			return nil, fmt.Errorf("missing )")
		}
		p.next()
		return e, nil
	case unicode.IsDigit(rune(tok[0])) || tok[0] == '.':
		n, err := strconv.ParseFloat(tok, 64)
		if err != nil {
			return nil, err
		}
		p.next()
		return func(map[string]float64) (float64, error) { return n, nil }, nil
	case unicode.IsLetter(rune(tok[0])) || tok[0] == '_':
		p.next()
		if tok == "math.sqrt" {
			if p.tok != "(" {
				return nil, fmt.Errorf("math.sqrt needs (")
			}
			p.next()
			arg, err := p.sum()
			if err != nil {
				return nil, err
			}
			if p.tok != ")" {
				return nil, fmt.Errorf("missing )")
			}
			p.next()
			return func(v map[string]float64) (float64, error) {
				x, err := arg(v)
				return math.Sqrt(x), err
			}, nil
		}
		name := tok
		return func(v map[string]float64) (float64, error) {
			x, ok := v[name]
			if !ok {
				return 0, fmt.Errorf("unknown name %q", name)
			}
			return x, nil
		}, nil
	}
	return nil, fmt.Errorf("unexpected %q", tok)
}
