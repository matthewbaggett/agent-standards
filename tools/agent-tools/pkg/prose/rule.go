package prose

import (
	"fmt"
	"io/fs"
	"path"
	"sort"
	"strings"

	"gopkg.in/yaml.v3"
)

// Finding is one problem that a rule found in a text.
type Finding struct {
	Check    string // rule name: Style.Rule
	Severity string
	Line     int // 1-based, in the source text
	Col      int // 1-based, in runes
	Message  string
	Match    string
	Link     string
}

// ruleFile is the YAML of one rule. Only the fields that the six supported kinds read are here.
// A key that this struct doesn't name makes the loader fail, so a new Vale feature never passes
// as a rule that silently does nothing.
type ruleFile struct {
	Extends     string                 `yaml:"extends"`
	Message     string                 `yaml:"message"`
	Description string                 `yaml:"description"`
	Link        string                 `yaml:"link"`
	Level       string                 `yaml:"level"`
	Scope       yaml.Node              `yaml:"scope"`
	Ignorecase  bool                   `yaml:"ignorecase"`
	Nonword     bool                   `yaml:"nonword"`
	Append      bool                   `yaml:"append"`
	Tokens      []interface{}          `yaml:"tokens"`
	Raw         []string               `yaml:"raw"`
	Exceptions  []string               `yaml:"exceptions"`
	Swap        map[string]interface{} `yaml:"swap"`
	Action      struct {
		Name   string   `yaml:"name"`
		Params []string `yaml:"params"`
	} `yaml:"action"`
	// occurrence
	Max   int    `yaml:"max"`
	Min   int    `yaml:"min"`
	Token string `yaml:"token"`
	// capitalization
	Match      string   `yaml:"match"`
	Style      string   `yaml:"style"`
	Indicators []string `yaml:"indicators"`
	Threshold  float64  `yaml:"threshold"`
	Prefix     string   `yaml:"prefix"`
	// conditional
	First  string `yaml:"first"`
	Second string `yaml:"second"`
	// metric
	Formula   string `yaml:"formula"`
	Condition string `yaml:"condition"`
}

// scopes decodes the scope key: a word, or a list of words.
func (f ruleFile) scopes() []string {
	switch f.Scope.Kind {
	case yaml.ScalarNode:
		return []string{f.Scope.Value}
	case yaml.SequenceNode:
		var out []string
		for _, n := range f.Scope.Content {
			out = append(out, n.Value)
		}
		return out
	}
	return nil
}

// rule is a compiled rule.
type rule struct {
	name   string
	file   ruleFile
	scopes []string
	run    checker
}

// checker runs one rule over one block of text.
type checker interface {
	check(b *block, st *state) []Finding
}

// loadRules reads every rule of the named styles from fsys: one folder for each style, one YAML
// file for each rule. A file of any other kind, or any unknown key, is an error.
func loadRules(fsys fs.FS, styles []string) ([]*rule, error) {
	var rules []*rule
	for _, style := range styles {
		entries, err := fs.ReadDir(fsys, style)
		if err != nil {
			return nil, fmt.Errorf("style %s: %w", style, err)
		}
		names := make([]string, 0, len(entries))
		for _, e := range entries {
			if !e.IsDir() && path.Ext(e.Name()) == ".yml" {
				names = append(names, e.Name())
			}
		}
		sort.Strings(names)
		for _, n := range names {
			p := path.Join(style, n)
			data, err := fs.ReadFile(fsys, p)
			if err != nil {
				return nil, err
			}
			var rf ruleFile
			dec := yaml.NewDecoder(strings.NewReader(string(data)))
			dec.KnownFields(true)
			if err := dec.Decode(&rf); err != nil {
				return nil, fmt.Errorf("rule %s: %w", p, err)
			}
			name := style + "." + strings.TrimSuffix(n, ".yml")
			r := &rule{name: name, file: rf, scopes: rf.scopes()}
			r.run, err = build(name, rf)
			if err != nil {
				return nil, fmt.Errorf("rule %s: %w", p, err)
			}
			rules = append(rules, r)
		}
	}
	return rules, nil
}

func build(name string, rf ruleFile) (checker, error) {
	switch rf.Extends {
	case "existence":
		return newExistence(name, rf)
	case "substitution":
		return newSubstitution(name, rf)
	case "occurrence":
		return newOccurrence(name, rf)
	case "capitalization":
		return newCapitalization(name, rf)
	case "conditional":
		return newConditional(name, rf)
	case "metric":
		return newMetric(name, rf)
	}
	return nil, fmt.Errorf("the rule kind %q isn't supported", rf.Extends)
}

// condSprintf mirrors Vale: it fills the verbs of a message, and tolerates a message with more
// verbs than values.
func condSprintf(format string, v ...interface{}) string {
	v = append(v, "")
	format += fmt.Sprint("%[", len(v), "]s")
	return fmt.Sprintf(format, v...)
}

func formatMessage(msg string, subs ...string) string {
	args := make([]interface{}, len(subs))
	for i, s := range subs {
		args[i] = s
	}
	return condSprintf(msg, args...)
}
