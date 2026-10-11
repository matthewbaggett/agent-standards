package prose

import (
	"strings"
	"unicode"

	"github.com/yuin/goldmark/ast"
	"golang.org/x/net/html"
	"golang.org/x/net/html/atom"
)

// blockTags end one run of prose and start another.
var blockTags = map[atom.Atom]bool{
	atom.P: true, atom.Div: true, atom.Li: true, atom.Ul: true, atom.Ol: true, atom.Table: true,
	atom.Tr: true, atom.Td: true, atom.Th: true, atom.Blockquote: true, atom.H1: true, atom.H2: true,
	atom.H3: true, atom.H4: true, atom.H5: true, atom.H6: true, atom.Section: true, atom.Article: true,
	atom.Header: true, atom.Footer: true, atom.Details: true, atom.Summary: true, atom.Dl: true,
	atom.Dt: true, atom.Dd: true, atom.Center: true, atom.Br: true, atom.Hr: true, atom.Nav: true,
	atom.Figure: true, atom.Figcaption: true, atom.Main: true, atom.Aside: true, atom.Thead: true,
	atom.Tbody: true,
}

// skipTags hold no prose.
var skipTags = map[atom.Atom]bool{
	atom.Script: true, atom.Style: true, atom.Pre: true, atom.Svg: true, atom.Head: true,
	atom.Template: true, atom.Iframe: true, atom.Noscript: true,
}

// htmlBlock reads the prose of a block of raw HTML. It starts a block of prose at each block tag.
func (s *scoper) htmlBlock(n ast.Node) {
	lines := n.Lines()
	if lines == nil || lines.Len() == 0 {
		return
	}
	var raw []byte
	base := lines.At(0).Start
	for i := 0; i < lines.Len(); i++ {
		seg := lines.At(i)
		raw = append(raw, seg.Value(s.src)...)
	}
	if hb, ok := n.(*ast.HTMLBlock); ok && hb.HasClosure() {
		raw = append(raw, hb.ClosureLine.Value(s.src)...)
	}

	z := html.NewTokenizer(strings.NewReader(string(raw)))
	var (
		runes []rune
		offs  []int
		pos   = 0
		skip  = 0
		kind  = kindParagraph
		level = 0
		stack []atom.Atom
	)
	flush := func() {
		defer func() { runes, offs = nil, nil }()
		runes, offs = collapseSpace(runes, offs)
		if len(runes) == 0 {
			return
		}
		lines := make([]int, len(runes))
		cols := make([]int, len(runes))
		ends := make([]int, len(runes))
		for i, o := range offs {
			lines[i], cols[i] = s.where(o)
			ends[i] = o + 1
		}
		blk := newBlock(kind, level, string(runes), lines, cols, append([]int{}, offs...), ends, s.src)
		s.out.blocks = append(s.out.blocks, blk)
		if kind == kindParagraph || kind == kindList || kind == kindQuote {
			s.out.summary += blk.text + "\n\n"
		}
	}
	context := func() (string, int) {
		for i := len(stack) - 1; i >= 0; i-- {
			switch stack[i] {
			case atom.H1, atom.H2, atom.H3, atom.H4, atom.H5, atom.H6:
				return kindHeading, int(stack[i]-atom.H1) + 1
			case atom.Li:
				return kindList, 0
			case atom.Blockquote:
				return kindQuote, 0
			case atom.Td, atom.Th:
				return kindCell, 0
			}
		}
		return kindParagraph, 0
	}

	for {
		tt := z.Next()
		if tt == html.ErrorToken {
			break
		}
		tokRaw := z.Raw()
		start := base + pos
		pos += len(tokRaw)
		switch tt {
		case html.StartTagToken, html.SelfClosingTagToken:
			name, _ := z.TagName()
			a := atom.Lookup(name)
			if skip > 0 {
				if skipTags[a] && tt == html.StartTagToken {
					skip++
				}
				continue
			}
			if skipTags[a] && tt == html.StartTagToken {
				flush()
				skip = 1
				continue
			}
			if blockTags[a] {
				flush()
				if a == atom.Br {
					continue
				}
				if tt == html.StartTagToken {
					stack = append(stack, a)
				}
				kind, level = context()
			}
		case html.EndTagToken:
			name, _ := z.TagName()
			a := atom.Lookup(name)
			if skip > 0 {
				if skipTags[a] {
					skip--
				}
				continue
			}
			if blockTags[a] {
				flush()
				for i := len(stack) - 1; i >= 0; i-- {
					if stack[i] == a {
						stack = stack[:i]
						break
					}
				}
				kind, level = context()
			}
		case html.TextToken:
			if skip > 0 {
				continue
			}
			text := html.UnescapeString(string(tokRaw))
			exact := text == string(tokRaw)
			for i, r := range text {
				runes = append(runes, r)
				if exact {
					offs = append(offs, start+i)
				} else {
					offs = append(offs, start)
				}
			}
		}
	}
	flush()
}

// collapseSpace trims a run of prose and reads each run of whitespace that holds a line break as
// that one line break.
func collapseSpace(runes []rune, offs []int) ([]rune, []int) {
	var outR []rune
	var outO []int
	for i := 0; i < len(runes); {
		if !unicode.IsSpace(runes[i]) {
			outR = append(outR, runes[i])
			outO = append(outO, offs[i])
			i++
			continue
		}
		j := i
		nl := -1
		for j < len(runes) && unicode.IsSpace(runes[j]) {
			if runes[j] == '\n' && nl < 0 {
				nl = j
			}
			j++
		}
		if nl >= 0 {
			outR = append(outR, '\n')
			outO = append(outO, offs[nl])
		} else {
			outR = append(outR, runes[i:j]...)
			outO = append(outO, offs[i:j]...)
		}
		i = j
	}
	// Trim the two ends.
	for len(outR) > 0 && unicode.IsSpace(outR[0]) {
		outR, outO = outR[1:], outO[1:]
	}
	for len(outR) > 0 && unicode.IsSpace(outR[len(outR)-1]) {
		outR, outO = outR[:len(outR)-1], outO[:len(outO)-1]
	}
	return outR, outO
}
