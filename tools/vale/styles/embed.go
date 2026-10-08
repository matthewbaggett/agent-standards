// Package styles holds the Vale rule files of this folder, built into the binary. The prose
// linter reads them from here, so a rule change needs a new build and no change of Go code.
package styles

import "embed"

// FS holds every rule file: one folder for each style, one YAML file for each rule.
//
//go:embed ASD-STE100 Microsoft Readability
var FS embed.FS
