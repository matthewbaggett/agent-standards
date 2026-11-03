package prose

import (
	"bytes"
	"html"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"unicode/utf8"

	"github.com/jdkato/prose/v3/segment"
	"github.com/yuin/goldmark/v2/ast"
	"github.com/yuin/goldmark/v2/extension"
	east "github.com/yuin/goldmark/v2/extension/ast"
	"github.com/yuin/goldmark/v2/parser"
	"github.com/yuin/goldmark/v2/text"
	"gopkg.in/yaml.v3"
)

// Block kinds. A rule of scope `text` or `sentence` reads every kind. A rule of scope `heading`
// reads only a heading.
const (
	kindParagraph = "paragraph"
	kindHeading   = "heading"
	kindList      = "list"
	kindQuote     = "quote"
	kindCell      = "cell"
	kindAlt       = "alt"  // the alternative text of an image: prose, but not part of the summary
	kindMeta      = "meta" // a value of the front matter
)

// block is one run of prose: a paragraph, a heading, a list item, a quote, or a table cell. Each
// rune of text knows the line and the column that it came from in the source.
type block struct {
	kind  string
	level int // heading level, 1 to 6
	text  string
	runes []rune
	lines []int
	cols  []int
	// starts and ends are the byte span of the source that made each rune. The text of a finding
	// is the source between the first and the last of its runes, markup included.
	starts, ends []int
	src          []byte
}

func newBlock(kind string, level int, text string, lines, cols, starts, ends []int, src []byte) *block {
	return &block{kind: kind, level: level, text: text, runes: []rune(text), lines: lines, cols: cols,
		starts: starts, ends: ends, src: src}
}

// raw is the source text of the runes lo to hi.
func (b *block) raw(lo, hi int) string {
	if lo < 0 || hi > len(b.runes) || lo >= hi {
		return ""
	}
	from, to := b.starts[lo], b.ends[hi-1]
	if from < 0 || to > len(b.src) || from > to {
		return ""
	}
	return string(b.src[from:to])
}

// slice returns the part of b between two rune offsets, as a block of its own.
func (b *block) slice(lo, hi int) *block {
	if lo < 0 {
		lo = 0
	}
	if hi > len(b.runes) {
		hi = len(b.runes)
	}
	return &block{
		kind: b.kind, level: b.level,
		text:  string(b.runes[lo:hi]),
		runes: b.runes[lo:hi], lines: b.lines[lo:hi], cols: b.cols[lo:hi],
		starts: b.starts[lo:hi], ends: b.ends[lo:hi], src: b.src,
	}
}

// pos is the line and the column of a rune offset. An offset past the end reports the last rune.
func (b *block) pos(i int) (int, int) {
	if len(b.lines) == 0 {
		return 1, 1
	}
	if i < 0 {
		i = 0
	}
	if i >= len(b.lines) {
		i = len(b.lines) - 1
	}
	return b.lines[i], b.cols[i]
}

var reEntity = regexp.MustCompile(`^&(?:#[0-9]{1,7}|#[xX][0-9a-fA-F]{1,6}|[A-Za-z][A-Za-z0-9]{1,31});`)

var goldMd = parser.New(parser.WithExtensions(extension.GFMParser, extension.FootnoteParser))

var (
	segOnce sync.Once
	segmtr  *segment.Segmenter
)

// sentences splits a block into sentences, the way Vale does, with the punkt model of prose.
func (b *block) sentences() []*block {
	segOnce.Do(func() {
		var err error
		segmtr, err = segment.New()
		if err != nil {
			panic("prose: loading the sentence model: " + err.Error())
		}
	})
	var out []*block
	for _, s := range segmtr.Segment(b.text) {
		lo := utf8.RuneCountInString(b.text[:s.Start])
		hi := lo + utf8.RuneCountInString(s.Text)
		out = append(out, b.slice(lo, hi))
	}
	return out
}

// parsed is the prose of a document, in order.
type parsed struct {
	blocks  []*block
	summary string // paragraphs, list items, and quotes, joined by blank lines: the input of the metrics
}

// splitFrontMatter finds a leading YAML block. It returns the lines of the block, and the source
// with the block blanked line for line, so that line numbers stay. A source with no block comes
// back as it is.
func splitFrontMatter(src string) (front, rest string) {
	if !strings.HasPrefix(src, "---\n") && !strings.HasPrefix(src, "---\r\n") {
		return "", src
	}
	lines := strings.SplitAfter(src, "\n")
	for i := 1; i < len(lines); i++ {
		t := strings.TrimRight(lines[i], "\r\n")
		if t == "---" || t == "..." {
			var sb strings.Builder
			for j := 0; j <= i; j++ {
				sb.WriteString("\n")
			}
			sb.WriteString(strings.Join(lines[i+1:], ""))
			return strings.Join(lines[1:i], ""), sb.String()
		}
	}
	return "", src
}

// frontMatterBlocks reads the top-level text values of a YAML block as blocks of prose. Vale reads
// these and no others: a list item or a nested value stays out.
func (s *scoper) frontMatterBlocks(front string) {
	var doc yaml.Node
	if err := yaml.Unmarshal([]byte(front), &doc); err != nil || len(doc.Content) == 0 {
		return
	}
	root := doc.Content[0]
	if root.Kind != yaml.MappingNode {
		return
	}
	for i := 1; i < len(root.Content); i += 2 {
		v := root.Content[i]
		if v.Kind != yaml.ScalarNode || v.Tag != "!!str" || v.Style&(yaml.LiteralStyle|yaml.FoldedStyle) != 0 {
			continue
		}
		// The block starts on line 2 of the file. A quote moves the text by one column.
		line := v.Line + 1
		col := v.Column
		if v.Style&(yaml.DoubleQuotedStyle|yaml.SingleQuotedStyle) != 0 {
			col++
		}
		if line-1 >= len(s.lineStarts) {
			continue
		}
		off := s.lineStarts[line-1] + col - 1
		var lines, cols, starts, ends []int
		exact := off+len(v.Value) <= len(s.src) && string(s.src[off:off+len(v.Value)]) == v.Value
		at := off
		for _, r := range v.Value {
			l, c := s.where(at)
			lines, cols, starts, ends = append(lines, l), append(cols, c), append(starts, at), append(ends, at+utf8.RuneLen(r))
			if exact {
				at += utf8.RuneLen(r)
			}
		}
		if strings.TrimSpace(v.Value) == "" {
			continue
		}
		s.out.blocks = append(s.out.blocks, newBlock(kindMeta, 0, v.Value, lines, cols, starts, ends, s.src))
	}
}

// parse reads Markdown and returns its prose. Code, raw HTML, and link addresses stay out.
func parse(src string) *parsed {
	front, rest := splitFrontMatter(src)
	b := []byte(src)
	s := &scoper{src: b, out: &parsed{}}
	s.lineStarts = []int{0}
	for i, c := range b {
		if c == '\n' {
			s.lineStarts = append(s.lineStarts, i+1)
		}
	}
	if front != "" {
		s.frontMatterBlocks(front)
	}
	// The parser reads the body from the blanked source, so that its line numbers stay the same.
	body := []byte(rest)
	s.src = body
	s.lineStarts = []int{0}
	for i, c := range body {
		if c == '\n' {
			s.lineStarts = append(s.lineStarts, i+1)
		}
	}
	doc := goldMd.Parse(body)
	s.walk(doc, nil)
	return s.out
}

type scoper struct {
	src        []byte
	lineStarts []int
	out        *parsed
	cur        int // the last source offset seen, for text that has no segment
}

// where returns the 1-based line and column of a byte offset.
func (s *scoper) where(off int) (int, int) {
	if off < 0 {
		off = 0
	}
	if off > len(s.src) {
		off = len(s.src)
	}
	i := sort.Search(len(s.lineStarts), func(i int) bool { return s.lineStarts[i] > off }) - 1
	col := utf8.RuneCount(s.src[s.lineStarts[i]:off]) + 1
	return i + 1, col
}

func (s *scoper) walk(n ast.Node, ctx []string) {
	for c := n.FirstChild(); c != nil; c = c.NextSibling() {
		switch c.Kind() {
		case ast.KindParagraph:
			s.emit(c, kindOf(ctx), 0)
		case ast.KindHeading:
			s.emit(c, kindHeading, c.(*ast.Heading).Level)
		case ast.KindHTMLBlock:
			s.htmlBlock(c.(*ast.HTMLBlock))
		case ast.KindCodeBlock, ast.KindThematicBreak:
			// not prose
		case ast.KindListItem:
			s.walk(c, append(ctx, kindList))
		case ast.KindBlockquote:
			s.walk(c, append(ctx, kindQuote))
		case east.KindTable:
			// The header and the body hold the rows. A row holds the cells.
			_ = ast.Walk(c, func(n ast.Node, entering bool) (ast.WalkStatus, error) {
				if entering && n.Kind() == east.KindTableCell {
					s.emit(n, kindCell, 0)
					return ast.WalkSkipChildren, nil
				}
				return ast.WalkContinue, nil
			})
		default:
			s.walk(c, ctx)
		}
	}
}

func kindOf(ctx []string) string {
	if len(ctx) > 0 {
		return ctx[0]
	}
	return kindParagraph
}

// emit reads the inline children of one block into a block of prose.
func (s *scoper) emit(n ast.Node, kind string, level int) {
	var sb strings.Builder
	var lines, cols, starts, ends []int
	add := func(str string, off int) {
		put := func(r rune, at, to int) {
			line, col := s.where(at)
			sb.WriteRune(r)
			lines = append(lines, line)
			cols = append(cols, col)
			starts = append(starts, at)
			ends = append(ends, to)
		}
		for i := 0; i < len(str); {
			// An HTML entity reads as the character that it names.
			if str[i] == '&' {
				if loc := reEntity.FindStringIndex(str[i:]); loc != nil && loc[0] == 0 {
					if dec := html.UnescapeString(str[i : i+loc[1]]); dec != str[i:i+loc[1]] {
						for _, r := range dec {
							put(r, off+i, off+i+loc[1])
						}
						i += loc[1]
						continue
					}
				}
			}
			r, size := utf8.DecodeRuneInString(str[i:])
			put(r, off+i, off+i+size)
			i += size
		}
	}
	// mask writes a run of asterisks, one for each rune: the place of text that no rule may read.
	mask := func(n, at int) {
		for i := 0; i < n; i++ {
			line, col := s.where(at)
			sb.WriteRune('*')
			lines = append(lines, line)
			cols = append(cols, col)
			starts = append(starts, at)
			ends = append(ends, at+1)
		}
	}
	// Vale loses the text of an emphasis (one marker, not two) that follows a code span in the
	// same block. The findings must agree with Vale, so this does the same.
	sawCode := false
	inEm := 0
	var inline func(ast.Node)
	inline = func(n ast.Node) {
		for c := n.FirstChild(); c != nil; c = c.NextSibling() {
			switch v := c.(type) {
			case *ast.Text:
				if v.Value.IsOwned() {
					// Text that has no source segment.
					str := []byte(v.Value.Str(s.src))
					add(string(str), s.find(str))
				} else {
					// The raw source, not the decoded value. add decodes the entities itself.
					idx := v.Value.Index()
					raw := s.src[idx.Start:idx.Stop]
					if inEm > 0 && sawCode {
						mask(utf8.RuneCount(raw), idx.Start)
					} else {
						add(string(raw), idx.Start)
					}
					s.cur = idx.Stop
				}
				if v.SoftLineBreak() || v.HardLineBreak() {
					add("\n", s.cur)
				}
			case *ast.AutoLink:
				// An address that stands for itself isn't prose. A www address, which the
				// link points elsewhere, counts as text.
				label := rawBytes(v.Label, s.src)
				at := s.find(label)
				if !bytes.Equal(label, v.Destination.Bytes(s.src)) {
					add(string(label), at)
				} else {
					mask(utf8.RuneCount(label), at)
				}
			case *ast.Emphasis:
				inEm++
				inline(v)
				inEm--
			case *ast.Strong:
				// Strong text ends the loss.
				sawCode = false
				inline(v)
			case *ast.CodeSpan:
				// A code span outside emphasis starts the loss. One inside emphasis ends it.
				sawCode = inEm == 0
				// Code reads as a run of asterisks, one for each rune, so that a rule can't match
				// it and the words around it keep their place.
				code := codeText(v, s.src)
				if code.n > 0 {
					mask(code.n, s.find([]byte(code.first)))
				}
			case *ast.Link:
				// A link ends the loss of emphasis after code.
				sawCode = false
				// A link whose text is its address says no more than the address does.
				if label := plainText(v, s.src); string(label) == v.Destination.Str(s.src) {
					mask(utf8.RuneCount(label), s.find(label))
					continue
				}
				inline(v)
			case *ast.Image:
				sawCode = false
				// The alternative text is a block of its own, out of the text around it.
				s.emit(v, kindAlt, 0)
			case *east.FootnoteReference:
				// The reference reads as its number.
				add(strconv.Itoa(v.Index), s.cur)
			case *ast.RawHTML:
				// not prose
			default:
				inline(c)
			}
		}
	}
	inline(n)
	raw := sb.String()
	trimmed := strings.TrimLeft(raw, " ")
	shift := utf8.RuneCountInString(raw) - utf8.RuneCountInString(trimmed)
	if strings.TrimSpace(trimmed) == "" {
		return
	}
	// A heading or a cell has no space at its end.
	trimmed = strings.TrimRight(trimmed, " \t")
	count := utf8.RuneCountInString(trimmed)
	blk := newBlock(kind, level, trimmed, lines[shift:shift+count], cols[shift:shift+count], starts[shift:shift+count], ends[shift:shift+count], s.src)
	s.out.blocks = append(s.out.blocks, blk)
	if kind == kindParagraph || kind == kindList || kind == kindQuote {
		s.out.summary += trimmed + "\n\n"
	}
}

// find places text that has no segment: the first place at or after the cursor.
func (s *scoper) find(v []byte) int {
	if i := bytes.Index(s.src[s.cur:], v); i >= 0 {
		s.cur += i
		return s.cur
	}
	return s.cur
}

type codeInfo struct {
	first string // the first run of the code, to find where it sits
	n     int    // its length in runes
}

// codeText reads the text of a code span.
func codeText(n *ast.CodeSpan, src []byte) codeInfo {
	text := string(rawBytes(n.Value, src))
	first := text
	if len(first) > 8 {
		first = first[:8]
	}
	return codeInfo{first: first, n: utf8.RuneCountInString(text)}
}

// plainText is the raw text of the text children of a node.
func plainText(n ast.Node, src []byte) []byte {
	var out []byte
	for c := n.FirstChild(); c != nil; c = c.NextSibling() {
		if t, ok := c.(*ast.Text); ok {
			out = append(out, rawBytes(t.Value, src)...)
		}
	}
	return out
}

// rawBytes returns the source text of a value, before goldmark decodes it. A value that owns its
// string has no source, so it returns the string.
func rawBytes[V interface {
	IsOwned() bool
	Index() text.Index
	Str([]byte) string
}](v V, src []byte) []byte {
	if v.IsOwned() {
		return []byte(v.Str(src))
	}
	idx := v.Index()
	return src[idx.Start:idx.Stop]
}
