#!/usr/bin/env php
<?php

declare(strict_types=1);

/**
 * Canonical copy: agent-standards/tools/vale/lint-prose-quality.php. Symlink this file, and .vale.ini
 * (agent-standards/tools/vale/vale.ini), into a consuming project as `bin/lint-prose-quality.php` and
 * `.vale.ini` respectively. See agent-standards/README.md's "Requirements on the consuming
 * project." The canonical style rules live alongside it, at tools/vale/styles/, and never need
 * copying into the consuming project at all: the shared `vale.ini` points `StylesPath` straight
 * into this submodule.
 *
 * Enforces the mechanical half of ASD-STE100 (docs/Topics/ASD-STE100.md, in this same
 * submodule): the "words to avoid" substitution table, and the "no semicolons" rule. It covers
 * every Markdown file in the repo (see inScope()). That is the scope ASD-STE100.md's own "Scope"
 * section names. This skips content reached through a symlink, because the repo the link points
 * into owns it and lints it already (see isSymlinkedIn()). It also surfaces two vendored
 * community Vale packages, Microsoft and Readability, as extra coverage.
 *
 * It also runs alex (github.com/get-alex/alex, meaning retext-equality and retext-profanities)
 * as a third check for insensitive or inconsiderate language: race, gender, ableism,
 * orientation. Vale's own three styles cover word choice, sentence structure, and readability.
 * None of them read for bias. `--code` does not widen alex's scope: alex has no per-language
 * comment extractor the way Vale does, so running it over a whole source file would read code
 * syntax as prose. See ALEX_ALLOWED_RULE_IDS below for the false-positive cost measured on this
 * repo's own docs, and why this script drops those specific rule IDs and the profanity source
 * outright rather than reporting them.
 *
 * Zero-tolerance: every reported finding blocks the build, from ASD-STE100, Microsoft,
 * Readability, or alex alike. There is no advisory tier. A check that would only ever generate
 * noise (measured, not guessed) goes away outright instead, rather than landing as a note nobody acts on.
 * See alexDroppedSources() and alexAllowedRuleIds().
 *
 * `--code` widens Vale's scope to source-code comments (see its own usage note below). It is
 * opt-in. A repo that has not read its comments to this standard before should not have them
 * gate CI the first time someone adds `--code` to a diff-scoped run elsewhere.
 *
 * The word matching itself is Vale (github.com/vale-cli/vale), not a hand-rolled regex,
 * configured by the shared .vale.ini, with the actual rules in tools/vale/styles/ASD-STE100/.
 * Vale is Markdown-aware on its own. Fenced code, inline code spans, link destinations, and,
 * importantly, table *cells* parse as what they are. Vale does not skip them wholesale, the way
 * a naive "any line with a `|` is data" heuristic would. A hand-rolled first pass at this script
 * (in its originating project) did exactly that. It missed hundreds of genuine
 * semicolons sitting in a schema-reference doc's own table cells, which were prose, just
 * formatted densely. That is a mistake worth knowing about before reaching for the same shortcut
 * again. This script's own job is only the diff-scoping below. The checking is Vale's.
 *
 * Sentence length, noun-cluster length, passive voice, and the rest of ASD-STE100's rule table
 * are real writing judgement, not something a style rule enforces without drowning the signal
 * in false positives. A project whose own docs lean on long, information-dense sentences on
 * purpose will find a sentence-length rule flags constantly. What remains is the
 * word-substitution table and the semicolon rule. Both are unambiguous, each has one clear fix,
 * and they are what tools/vale/styles/ASD-STE100/ checks. Two entries
 * from the table stay out of it on purpose:
 *   - "since" (to mean "because") is not checked: telling its causal sense from its ordinary
 *     temporal one ("since Tuesday") needs reading the sentence, not matching it.
 *   - "terminate" is not checked: it collides with "terminate" as a Technical Verb (ASD-STE100.md's
 *     own carve-out) more often than with the general dictionary sense the table means to
 *     replace with "stop" or "end." Transport Layer Security (TLS) termination and container
 *     termination are the common cases. That holds in enough of the projects this style has
 *     run on to make the rule mostly noise.
 *
 * `--base` stays diff-scoped for a consuming project that wants a cheap PR check, or for a
 * manual look at just what a branch adds. This repo's own CI (`.github/workflows/ci.yml`) does
 * not use it: `ci.yml` runs `--all --code` on every PR and every push to `main`, so a file's
 * pre-existing prose is never exempt once this repo tracks it. See ASD-STE100.md's Scope section
 * for the policy this enforces.
 *
 * `--base` diffs the merge base of <ref> and HEAD with the working tree, not `<ref>...HEAD`.
 * On a clean tree, as in CI, the two give the same diff. A pre-commit hook is different. There,
 * HEAD does not hold the new commit yet, so `<ref>...HEAD` cannot see the staged prose at all. The
 * diff reads the working tree and not the index, because Vale reads the file on disk. So the line
 * numbers in the diff match the line numbers in Vale's findings.
 *
 * `--staged` makes `--base` read the index instead of the working tree. Use it in a pre-commit
 * hook. The index holds exactly what the commit records. The working tree can differ from it:
 * a file can be only partly staged, and a hook that does not stash (hk's `stash = "none"`) leaves
 * the unstaged edits on disk. Without `--staged`, a staged fault with an unstaged fix on top
 * passes, and an unstaged fault that the commit leaves out blocks. With `--staged`, the diff is
 * `git diff --cached`, and Vale reads a scratch copy of each file's staged blob. The copy keeps
 * the file's path and extension, so `--code` still reads its comments. The baseline and the
 * report read the same copy, so their line text is the staged text. The check skips a staged
 * file that git records as a symlink, because the repo it points into owns it (see isSymlinkedIn()).
 * A file that is not staged is not in the commit, so the check skips it.
 *
 * A merge in progress needs one more step. During a merge commit, HEAD is still the branch tip,
 * so the merge base of <ref> and HEAD is the old fork point of the branch. A diff from that
 * point holds every line that the merged side added since the fork. The check would then read
 * old prose that the branch never touched. So when MERGE_HEAD exists, the script runs
 * `git merge-base <ref> HEAD <each MERGE_HEAD>`. That gives the merge base of <ref> and the
 * merge commit that the hook is about to record. When the merged side holds <ref>, the result
 * is <ref> itself. The diff then holds only the lines of the branch and the conflict fixes.
 * With no merge in progress, the script runs `git merge-base <ref> HEAD` as before.
 *
 * `--file <path>` is a third mode, for a skill that drafts tracker prose (an issue body, a PR
 * body, a comment) into a scratch file before handing it to `tea`. That file is never part of
 * this repo's tracked tree, so neither `--base`'s git diff nor `--all`'s directory walk can
 * reach it. `--file` checks exactly the one path given, in full, to the same rules.
 * A skill's own phase for writing a body to a file gains one more step this way: write it, lint
 * it with `--file`, fix every finding, then pass it to `tea`.
 *
 * `--baseline <file>` lets a repo adopt the whole-tree mode before its old prose is clean. The
 * file lists the findings the repo already has. A finding in the file does not block. A finding
 * that is not in the file blocks as usual. Each entry keys on the path, the rule, and a hash of
 * the line's text, not on the line number, so an edit elsewhere in the file does not turn an
 * old finding into a new one. Counts cover the same finding on two identical lines. Fixing a
 * baselined finding never fails the build. The run only says how many entries no longer match, so the
 * file can shrink. `--write-baseline <file>` writes the current findings in the same format.
 * Run it with the same scope flags as the check, for example `--all --code`.
 *
 * Usage:
 *   bin/lint-prose-quality.php [--base <ref>] [--staged] [--all] [--file <path>] [--code]
 *                              [--annotate] [--baseline <file>] [--write-baseline <file>]
 *
 *   --base <ref>   Diff with this git ref. Check only lines added since it, committed or
 *                  not (staged and unstaged lines count too).
 *                  Default: origin/main (falls back to main).
 *   --staged       With --base: read the index, not the working tree, so the check sees what
 *                  the next commit records. For a pre-commit hook. See the `--staged` paragraph.
 *   --all          Whole-tree: check every line of every in-scope file, regardless of history.
 *   --file <path>  Check this one file in full, in or out of the repo's own scope. It suits a
 *                  scratch file a skill drafted (an issue/PR/comment body) before submitting it.
 *                  The linter reads a `.txt`, `.text`, or extensionless file as Markdown. Any other
 *                  extension that `.vale.ini` does not name exits 2, not a silent pass.
 *   --code         Widen scope to source-code comments too (`.vale.ini`'s code-extension
 *                  section, covering php/js/mjs/cjs/ts/go/py/rb by default, but not `sh`, since
 *                  Vale cannot read comments out of it), on top of whichever of
 *                  --base/--all is in effect. `git ls-files` finds the tracked files, so
 *                  this respects .gitignore the same way the rest of the repo does. Off by
 *                  default: ASD-STE100.md's own "Scope" section names Markdown files as
 *                  what this standard covers day to day, and most repos'
 *                  source comments were never written to it. So this flag is for a repo that
 *                  has opted in, not a silent scope change for everyone already using --all.
 *                  A finding in a code span, a fenced block, an address, or a `@see` target
 *                  does not count (see maskedCodeLines()).
 *   --annotate     Also print each blocking violation as a `::error file=…,line=…::…` line
 *                  (the GitHub/Forgejo Actions workflow-command format), so it surfaces as an
 *                  inline annotation on the file instead of only in the raw job log.
 *   --baseline <file>        Do not block on a finding this file lists. See the `--baseline` paragraph.
 *   --write-baseline <file>  Write every current finding to this file, then exit 0.
 *
 * Exit 0 = no finding from ASD-STE100, Microsoft, Readability, or alex. Exit 1 = at least one
 * finding, and every finding this script reports blocks. Exit 2 = could not run the check.
 */

/**
 * @param list<string> $command
 */
function ste100Run(array $command): string
{
    $process = proc_open($command, [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
    if (false === $process) {
        return '';
    }

    $stdout = stream_get_contents($pipes[1]) ?: '';
    fclose($pipes[1]);
    fclose($pipes[2]);
    proc_close($process);

    return $stdout;
}

function ste100RunStatus(array $command): int
{
    $process = proc_open($command, [1 => ['pipe', 'w'], 2 => ['pipe', 'w']], $pipes);
    if (false === $process) {
        return -1;
    }

    stream_get_contents($pipes[1]);
    stream_get_contents($pipes[2]);
    fclose($pipes[1]);
    fclose($pipes[2]);

    return proc_close($process);
}

/**
 * The commits that a merge in progress brings in, one for each line of MERGE_HEAD. The list is
 * empty when no merge is in progress. See the merge paragraph of the file docblock.
 *
 * @return list<string>
 */
function mergeInHeads(): array
{
    if ('' === trim(ste100Run(['git', 'rev-parse', '-q', '--verify', 'MERGE_HEAD']))) {
        return [];
    }

    $file = trim(ste100Run(['git', 'rev-parse', '--git-path', 'MERGE_HEAD']));
    $lines = is_file($file) ? (file($file, FILE_IGNORE_NEW_LINES | FILE_SKIP_EMPTY_LINES) ?: []) : [];

    return array_values(array_filter(array_map('trim', $lines), static fn (string $sha): bool => '' !== $sha));
}

function resolveBase(?string $explicit): ?string
{
    $candidates = [
        $explicit,
        getenv('BASE_SHA') ?: null,
        ($ref = getenv('BASE_REF')) ? "origin/{$ref}" : null,
        'origin/main',
        'main',
    ];

    foreach ($candidates as $candidate) {
        if (null === $candidate || '' === $candidate) {
            continue;
        }
        if (0 === ste100RunStatus(['git', 'rev-parse', '--verify', '--quiet', $candidate . '^{commit}'])) {
            return $candidate;
        }
    }

    return null;
}

/**
 * Whether $path is in ASD-STE100's scope for this repo: every Markdown file, at any depth.
 *
 * An earlier version listed paths instead: root CLAUDE.md and README.md, docs/**, and
 * skills/commands at the root or under .claude/. Each list missed something real. First it
 * skipped a consuming project's .claude/ skills and commands (FilingCabinet #89). Later it
 * skipped languages/<lang>/CLAUDE.md and frameworks/<name>/CLAUDE.md, which consuming projects
 * `@`-import as rules. A Markdown file in the repo is prose a person or an agent reads, so the
 * scope is now the file type, not a list of places.
 */
function inScope(string $path): bool
{
    return str_ends_with($path, '.md');
}

/**
 * @return list<string> every in-scope path for --all: each Markdown file git tracks, plus each
 * untracked one that .gitignore does not exclude, so the check reads a new doc before its first `git
 * add`. Git lists neither the files inside a submodule nor the files below a symlinked
 * directory. A tracked symlink to a Markdown file is still listed, so isSymlinkedIn() drops it.
 */
function everyInScopeFile(string $root): array
{
    $output = ste100Run(['git', '-C', $root, 'ls-files', '--cached', '--others', '--exclude-standard', '--', '*.md']);
    $files = [];
    foreach (explode("\n", trim($output)) as $path) {
        if ('' === $path || !is_file($root . '/' . $path) || isSymlinkedIn($root . '/' . $path, $root)) {
            continue;
        }
        $files[] = $path;
    }

    sort($files);

    return array_values(array_unique($files));
}

/**
 * Whether a symlink at or below $root leads to $path. That covers the file itself
 * being a symlink, and the file sitting in a symlinked directory
 * (`.claude/skills/triage-loop -> ../agent-standards/skills/triage-loop`).
 *
 * Such a file belongs to whichever repo the link points into, normally this one, symlinked into a
 * consuming project so the two share one canonical copy. **A consuming project must not lint it.**
 * The owning repo lints it already, so a second pass reports the same findings twice, and it
 * reports them somewhere nobody can fix them. The consumer's side holds the file read-only,
 * so a `--all` audit would fail on prose that project never wrote and cannot edit. `--all` is the
 * only mode that can reach one at all, because git records a symlink as the link itself, so a
 * diff never names a path underneath one.
 *
 * `is_dir()` and `glob()` both follow symlinks, so neither can draw this distinction on its own.
 * That is the point of checking here rather than leaning on either.
 */
function isSymlinkedIn(string $path, string $root): bool
{
    if (is_link($path)) {
        return true;
    }

    for ($dir = \dirname($path); \strlen($dir) > \strlen($root); $dir = \dirname($dir)) {
        if (is_link($dir)) {
            return true;
        }
    }

    return false;
}

/**
 * The extensions `--code` widens scope to, in sync with `.vale.ini`'s
 * `[*.{php,js,mjs,cjs,ts,go,py,rb}]` section. Vale only extracts comments for a file whose
 * extension has a matching section there, so adding one to this list without the other either
 * lints nothing (missing from `.vale.ini`) or walks files Vale skips without a word (missing here).
 * `sh` stays out of this list on purpose. See `.vale.ini`'s comment on its own `sh`-less section.
 *
 * @return list<string>
 */
function codeExtensions(): array
{
    return ['php', 'js', 'mjs', 'cjs', 'ts', 'go', 'py', 'rb'];
}

/** Whether $path's extension is one `--code` covers. */
function codeInScope(string $path): bool
{
    $ext = pathinfo($path, PATHINFO_EXTENSION);

    return \in_array($ext, codeExtensions(), true);
}

/**
 * Every git-tracked file matching `codeExtensions()`, for `--all --code`. `git ls-files`
 * rather than a directory walk, so this respects .gitignore (vendor/, node_modules/, a build
 * output directory) the same way every other check in this repo does, instead of re-deriving
 * its own exclude list.
 *
 * @return list<string>
 */
function everyCodeFile(string $root): array
{
    $patterns = array_map(static fn (string $ext): string => "*.{$ext}", codeExtensions());
    $output = ste100Run(array_merge(['git', '-C', $root, 'ls-files', '--'], $patterns));
    $files = array_values(array_filter(explode("\n", trim($output)), static fn (string $p): bool => '' !== $p));
    sort($files);

    return $files;
}

/**
 * Line numbers (1-indexed, in the working-tree file) that the diff from commit $since to the
 * working tree adds to $path. $since is the merge base of the base ref and HEAD (during a merge,
 * of the base ref and the merge commit to come), so the diff
 * holds the branch's commits plus any staged or unstaged edit (#1803 in Someones.Computer). The
 * working tree is the file Vale reads, so these line numbers match Vale's. The `-U0` flag
 * reports only changed lines, none of context, so every `+` line advances the running new-file line counter
 * that each `@@ -a,b +c,d @@` hunk header seeds. Every `-` line skips without advancing it,
 * because it names a line that no longer exists in the new file.
 *
 * With $staged, the diff runs from $since to the index (`--cached`), and the line numbers are in
 * the staged blob instead. See the `--staged` paragraph of the file docblock.
 *
 * @return list<int>
 */
function addedLineNumbers(string $since, string $path, bool $staged = false): array
{
    $diff = ste100Run(array_merge(['git', 'diff', '-U0'], $staged ? ['--cached'] : [], [$since, '--', $path]));
    $added = [];
    $lineNo = null;

    foreach (explode("\n", $diff) as $line) {
        if (1 === preg_match('/^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@/', $line, $m)) {
            $lineNo = (int) $m[1];

            continue;
        }
        if (null === $lineNo || str_starts_with($line, '+++') || str_starts_with($line, '---')) {
            continue;
        }
        if (str_starts_with($line, '+')) {
            $added[] = $lineNo;
            ++$lineNo;
        } elseif (str_starts_with($line, '-')) {
            // A removed line names no position in the new file.
        }
    }

    return $added;
}

/** Replaces each character of $text with a NUL byte, one for each character. */
function maskSpan(string $text): string
{
    return preg_replace('~.~us', "\0", $text) ?? $text;
}

/**
 * A copy of a source file's lines in which each character that is not prose is a NUL byte. Vale
 * reads a code comment as plain text, not as Markdown, so a code span, an address, or a `@see`
 * target in a comment reaches every rule as if it were prose. A failure code such as
 * `F-9AMCVNQ9` then trips Microsoft.AMPM, the `-1` in a git command trips Microsoft.Negative,
 * and `matthew@baggett.me` trips Microsoft.FirstPerson. A fix would change a fact, so each one
 * could only stay in a baseline (agent-standards #142).
 *
 * Vale's own `TokenIgnores` and `BlockIgnores` apply only to markup formats. Probed on Vale 3.21:
 * they have no effect on a `.php` file's comments. So dropMaskedFindings() drops each finding
 * whose match touches a masked character. Vale still reads the real file. So the mask can only
 * remove a finding. It cannot add one, and it cannot change what Vale takes as a comment. The mask
 * covers these:
 *
 *   - A code span, with its backticks. A span opens with a run of backticks and closes at the
 *     next run of the same length, as in Markdown. A run with no match is plain text. On
 *     comment lines (lines that start with `*`, `/*`, `//`, or `#`), a span can go on to the
 *     next line of the same paragraph. A blank comment line, a fence, or the end of the comment
 *     ends the paragraph. On any other line, a span must close on the same line.
 *   - Each line inside a fenced block (a line that starts with ``` or ~~~ after the comment
 *     prefix). A line with `*` + `/` closes the block. So does a line without the comment prefix
 *     of the line that opened it.
 *   - A URL (`scheme://...`, less a last punctuation mark) and an email address.
 *   - The target of `@see` and `@link`, with or without the braces.
 *
 * An exact quote in double quotes is not masked. Its words are prose, and a mask would hide real
 * faults in the prose around it. A quote that gives a finding stays in the baseline. See
 * docs/Topics/Prose-Quality.md.
 *
 * @return list<string>
 */
function maskedCodeLines(string $text): array
{
    $lines = explode("\n", $text);

    // Fenced blocks first. A fence line, or a line in the block, is in no paragraph.
    $fence = null; // null = not in a fence, else the comment prefix of the line that opened it
    $inFence = [];
    foreach ($lines as $i => $line) {
        $isFence = 1 === preg_match('%^\s*(\*+|//+|#+)?\s*(```|~~~)%', $line, $m);
        $inFence[$i] = $isFence || null !== $fence;
        if (null !== $fence) {
            $closesBlock = str_contains($line, '*/')
                || ('' !== $fence && 1 !== preg_match('~^\s*' . preg_quote($fence, '~') . '~', $line));
            if ($isFence || $closesBlock) {
                $fence = null;
            } else {
                $lines[$i] = maskSpan($line);
            }
        } elseif ($isFence) {
            $fence = $m[1] ?? '';
        }
    }

    // Then code spans, one paragraph at a time. A line that is not a comment line is a
    // paragraph of its own.
    $paragraphs = [];
    $current = [];
    foreach ($lines as $i => $line) {
        $commentLine = 1 === preg_match('~^\s*(/\*+|\*|//|#)~', $line, $c);
        $blank = $commentLine && '' === trim(substr($line, \strlen($c[0])), " \t*/");
        if (!$commentLine || $blank || $inFence[$i] || str_starts_with(ltrim($line), '/*')) {
            if ([] !== $current) {
                $paragraphs[] = $current;
            }
            $current = [];
        }
        if (!$inFence[$i] && !$blank) {
            $current[] = $i;
        }
        if (!$commentLine || str_contains($line, '*/')) {
            if ([] !== $current) {
                $paragraphs[] = $current;
            }
            $current = [];
        }
    }
    if ([] !== $current) {
        $paragraphs[] = $current;
    }
    foreach ($paragraphs as $indexes) {
        $joined = implode("\n", array_map(static fn (int $i): string => $lines[$i], $indexes));
        $joined = preg_replace_callback(
            '~(?<!`)(`+)(?!`).+?(?<!`)\1(?!`)~su',
            static fn (array $s): string => preg_replace('~[^\n]~u', "\0", $s[0]) ?? $s[0],
            $joined,
        ) ?? $joined;
        foreach (explode("\n", $joined) as $n => $maskedLine) {
            $lines[$indexes[$n]] = $maskedLine;
        }
    }

    $mask = static fn (array $s): string => maskSpan($s[0]);
    $out = [];
    foreach ($lines as $line) {
        $line = preg_replace_callback(
            '~\b[a-z][a-z0-9+.-]*://[^\s<>"\'`\0]*[^\s<>"\'`\0.,;:!?)\]]|[\w.+-]+@[\w-]+(?:\.[\w-]+)+~iu',
            $mask,
            $line,
        ) ?? $line;
        $line = preg_replace_callback(
            '~(@(?:see|link)\s+)([^\s}]+)~u',
            static fn (array $s): string => $s[1] . maskSpan($s[2]),
            $line,
        ) ?? $line;
        $out[] = $line;
    }

    return $out;
}

/**
 * Drops each finding in a source file whose match touches a character that maskedCodeLines()
 * masks. A Markdown file keeps every finding, because Vale already skips code there.
 *
 * Vale's `Span` is not exact in a code file. On a one-line docblock it is two columns too far
 * left. So this function finds the `Match` text in the real line, at the place nearest to the
 * `Span` start, and reads the mask there. A finding whose `Match` is not on its line stays.
 *
 * @param array<string, list<array{Line: int, Span?: array{0: int, 1: int}, Check: string, Message: string, Match: string}>> $byFile
 *
 * @return array<string, list<array{Line: int, Span?: array{0: int, 1: int}, Check: string, Message: string, Match: string}>>
 */
function dropMaskedFindings(string $root, array $byFile): array
{
    foreach ($byFile as $path => $items) {
        if (!codeInScope($path)) {
            continue;
        }
        $lines = fileLines($root, $path);
        $masked = maskedCodeLines(implode("\n", $lines));
        $byFile[$path] = array_values(array_filter($items, static function (array $it) use ($lines, $masked): bool {
            $line = $lines[$it['Line'] - 1] ?? '';
            $match = $it['Match'];
            $near = ($it['Span'][0] ?? 1) - 1;
            $at = null;
            for ($pos = mb_strpos($line, $match); false !== $pos && '' !== $match; $pos = mb_strpos($line, $match, $pos + 1)) {
                if (null === $at || abs($pos - $near) < abs($at - $near)) {
                    $at = $pos;
                }
            }
            if (null === $at) {
                return true;
            }

            return !str_contains(mb_substr($masked[$it['Line'] - 1] ?? '', $at, mb_strlen($match)), "\0");
        }));
    }

    return array_filter($byFile, static fn (array $items): bool => [] !== $items);
}

/**
 * Vale 3.21.0 has no comment lexer for `.mjs` and `.cjs`. It reads the whole file as prose, so
 * every `;` that ends a code line trips ASD-STE100.NoSemicolons (#146). A `[formats]` mapping
 * of `mjs = js` does not fix this. With that mapping Vale reports nothing at all for the file,
 * comments included. So runVale() hands Vale a temporary copy that has the `.js` extension and
 * maps each finding back to the real path. The copy has the same text, so every line number
 * stays right.
 *
 * @return array<string, string> The extensions that need a copy, each with the extension of the copy.
 */
function valeExtensionAliases(): array
{
    return ['mjs' => 'js', 'cjs' => 'js'];
}

/**
 * Splits $files into two groups. Vale reads the first group in place. It reads the second
 * group through a temporary copy. Writes each copy into $dir.
 *
 * @param list<string> $files
 *
 * @return array{0: list<string>, 1: array<string, string>} The paths for Vale, and a map
 *                                                          from each copy's path to the real path.
 */
function valeAliasCopies(string $root, string $dir, array $files): array
{
    $aliases = valeExtensionAliases();
    $paths = [];
    $copies = [];
    foreach ($files as $i => $file) {
        $ext = pathinfo($file, PATHINFO_EXTENSION);
        $text = isset($aliases[$ext]) ? @file_get_contents(str_starts_with($file, '/') ? $file : $root . '/' . $file) : false;
        if (false === $text) {
            $paths[] = $file;

            continue;
        }
        $copy = $dir . '/' . $i . '-' . pathinfo($file, PATHINFO_FILENAME) . '.' . $aliases[$ext];
        file_put_contents($copy, $text);
        $paths[] = $copy;
        $copies[$copy] = $file;
    }

    return [$paths, $copies];
}

/**
 * The command that runs Vale. The function returns `vcs vale` when the vcs binary has that verb
 * (v0.0.12 and later, as the ci-runner image ships it). Else it returns the `vale` binary. An
 * older vcs has no such verb, so the probe fails. The answer holds for the whole run.
 *
 * @return list<string>
 */
function valeCommand(): array
{
    static $command = null;
    if (null === $command) {
        exec('vcs vale --version >/dev/null 2>&1', $unused, $status);
        $command = 0 === $status ? ['vcs', 'vale'] : ['vale'];
    }

    return $command;
}

/** True when Vale says that it has no grammar for a language it reads. */
function missingGrammar(string $stderr): bool
{
    return 1 === preg_match('/grammar "[^"]+" is not installed/', $stderr);
}

/**
 * Runs the Vale command in $root.
 *
 * @param list<string> $args
 *
 * @return array{0: string, 1: string} STDOUT and STDERR
 */
function callVale(string $root, array $args): array
{
    $process = proc_open(
        array_merge(valeCommand(), $args),
        [1 => ['pipe', 'w'], 2 => ['pipe', 'w']],
        $pipes,
        $root,
    );
    if (false === $process) {
        fwrite(STDERR, "lint-prose-quality: could not run vale. Is it installed? (mise install)\n");

        exit(2);
    }
    [$stdout, $stderr] = drainPipes($pipes);
    fclose($pipes[1]);
    fclose($pipes[2]);
    proc_close($process);

    return [$stdout, $stderr];
}

/**
 * Downloads the tree-sitter grammars that the sections of .vale.ini need, into its StylesPath.
 * Vale 3.28 does not build them in. The fork in `vcs` has no release number, so this function says
 * where to fetch from. Upstream has no 3.28.2 release, so the default is 3.28.1. Set
 * VALE_GRAMMARS_URL to use another source.
 */
function syncGrammars(string $root): void
{
    if (false === getenv('VALE_GRAMMARS_URL')) {
        putenv('VALE_GRAMMARS_URL=https://github.com/vale-cli/vale/releases/download/v3.28.1');
    }
    fwrite(STDERR, "lint-prose-quality: fetching the Vale grammars (vale sync)\n");
    [$stdout, $stderr] = callVale($root, ['--config', '.vale.ini', 'sync']);
    fwrite(STDERR, $stderr);
}

/**
 * Runs Vale over $files (relative to $root, which is also where .vale.ini lives) and returns its
 * findings, keyed by the same relative path, less the ones dropMaskedFindings() drops. Vale's own
 * exit code is non-zero whenever it finds
 * anything. That is its normal "I ran and found issues" result, not a failure to run it, so only
 * a stdout that is not the JSON array Vale always emits (even for a clean run: `{}`) means it
 * did not run at all.
 *
 * @param list<string> $files
 *
 * @return array<string, list<array{Line: int, Check: string, Message: string, Match: string}>>
 */
function runVale(string $root, array $files): array
{
    if ([] === $files) {
        return [];
    }

    $dir = sys_get_temp_dir() . '/lint-prose-quality-' . bin2hex(random_bytes(6));
    mkdir($dir, 0700);
    [$paths, $copies] = valeAliasCopies($root, $dir, $files);

    $args = array_merge(['--config', '.vale.ini', '--output=JSON'], $paths);
    [$stdout, $stderr] = callVale($root, $args);
    if (missingGrammar($stderr)) {
        // A download from GitHub can time out, so try the sync more than once.
        for ($try = 1; $try <= 3 && missingGrammar($stderr); ++$try) {
            sleep($try - 1);
            syncGrammars($root);
            [$stdout, $stderr] = callVale($root, $args);
        }
        // Without the grammar, Vale guesses where the comments are. It reads code lines as
        // prose, and it misses one-line block comments. So do not report its findings.
        if (missingGrammar($stderr)) {
            fwrite(STDERR, "lint-prose-quality: a Vale grammar is still missing after vale sync.\n" . $stderr);

            exit(2);
        }
    }

    array_map('unlink', $copies ? array_keys($copies) : []);
    @rmdir($dir);

    $decoded = json_decode($stdout, true);
    if (!\is_array($decoded)) {
        fwrite(STDERR, "lint-prose-quality: vale did not return valid JSON. Is it installed, and is .vale.ini valid?\n");
        fwrite(STDERR, $stderr);

        exit(2);
    }
    foreach ($copies as $copy => $real) {
        if (isset($decoded[$copy])) {
            $decoded[$real] = $decoded[$copy];
            unset($decoded[$copy]);
        }
    }

    /** @var array<string, list<array{Line: int, Span?: array{0: int, 1: int}, Check: string, Message: string, Match: string}>> $decoded */
    return dropMaskedFindings($root, $decoded);
}

/**
 * alex's own retext-profanities module warns that a word "might be profane sometimes." A run
 * over every in-scope file in this repo (25 files), at the point this check went in, produced 132 findings, all false positives (`dead`, `fire`, `kill`, `attack`, `trap`,
 * `execute`, `failure`, and the like, which are ordinary CI, security and git vocabulary rather
 * than profanity). Zero of them were a real lead. That is not "advisory, read with judgement."
 * It is pure noise with no signal in it, so this script drops the source outright.
 *
 * @return list<string>
 */
function alexDroppedSources(): array
{
    return alexFilter()['droppedSources'];
}

/**
 * The two drop lists, from tools/alex/filter.json. tools/vale/lint-prose.sh reads the same
 * file, so a tracker body and a tracked file drop the same findings.
 *
 * @return array{droppedSources: list<string>, droppedRuleIds: list<string>}
 */
function alexFilter(): array
{
    static $filter = null;
    if (null === $filter) {
        $decoded = json_decode((string) file_get_contents(\dirname(__DIR__) . '/alex/filter.json'), true);
        $filter = [
            'droppedSources' => array_values($decoded['droppedSources'] ?? []),
            'droppedRuleIds' => array_values($decoded['droppedRuleIds'] ?? []),
        ];
    }

    return $filter;
}

/**
 * retext-equality rule IDs dropped for the same reason, measured the same way: each is a
 * generic English word this repo's docs use constantly in its ordinary, non-charged sense.
 * `just` alone was 73 of the 125 retext-equality findings across those same 25 files. `host`
 * (Docker/CI usage), `obvious`/`simple`/`clearly`/`easy` (condescension-adjacent, but about
 * tone, not bias, and already covered by Microsoft's own condescension rules where it
 * matters) made up most of the rest. What remains after dropping these is exactly the
 * "a hit is a lead a human confirms" case advisory output is for: three findings across the
 * whole corpus at the time of measurement, one ableist noun and twice `invalid`.
 *
 * @return list<string>
 */
function alexAllowedRuleIds(): array
{
    return alexFilter()['droppedRuleIds'];
}

/**
 * Reads a `proc_open()` process's stdout and stderr pipes to completion concurrently, so
 * neither one can deadlock the other. See runAlex()'s own comment at its call site for the
 * exact failure this avoids. $pipes is the by-reference array `proc_open()` fills in for
 * descriptors 1 and 2.
 *
 * @param array<int, resource> $pipes
 *
 * @return array{0: string, 1: string} [stdout, stderr]
 */
function drainPipes(array $pipes): array
{
    stream_set_blocking($pipes[1], false);
    stream_set_blocking($pipes[2], false);

    $buffers = [1 => '', 2 => ''];
    $open = [1 => true, 2 => true];

    while ($open[1] || $open[2]) {
        $read = [];
        foreach ([1, 2] as $fd) {
            if ($open[$fd]) {
                $read[] = $pipes[$fd];
            }
        }

        $write = null;
        $except = null;
        if (false === @stream_select($read, $write, $except, 1)) {
            break;
        }

        foreach ([1, 2] as $fd) {
            if (!$open[$fd] || !\in_array($pipes[$fd], $read, true)) {
                continue;
            }

            $chunk = fread($pipes[$fd], 65536);
            if ('' === $chunk || false === $chunk) {
                if (feof($pipes[$fd])) {
                    $open[$fd] = false;
                }

                continue;
            }

            $buffers[$fd] .= $chunk;
        }
    }

    return [$buffers[1], $buffers[2]];
}

/**
 * Runs alex over $files (relative to $root) and returns findings in the same shape runVale()
 * returns, so they merge into the same $byFile array. Every alex finding comes back as
 * `Check: "Alex.<ruleId>"` and blocks the build like any other finding. See
 * alexDroppedSources()/alexAllowedRuleIds() earlier for the noise this drops before it ever
 * reaches that point.
 *
 * tools/alex/run-alex.sh decides where alex comes from: ALEX_ROOT, then tools/alex/node_modules,
 * then the php8.5-tools runner image through `docker run`. So a local run needs no npm install
 * on the host. A job in that image sets ALEX_ROOT=/opt/alex. The shell script also gives this
 * script's reporter path and the Node flags. See its header.
 *
 * alex is optional, not a hard requirement like Vale. When run-alex.sh finds no alex, it exits 3.
 * The script prints a note on STDERR, and every other check still runs, rather than the whole
 * script exiting 2 the way a missing Vale install does.
 *
 * @param list<string> $files
 *
 * @return array<string, list<array{Line: int, Check: string, Message: string, Match: string}>>
 */
function runAlex(string $root, array $files): array
{
    if ([] === $files) {
        return [];
    }

    // __DIR__ is the resolved, real path (tools/vale/), not the consuming project's bin/.
    // See the $root comment below for why that distinction matters here, in reverse: this
    // needs the submodule's own real location, not the caller's.
    $runAlex = \dirname(__DIR__) . '/alex/run-alex.sh';

    // run-alex.sh sets NO_UPDATE_NOTIFIER and NODE_NO_WARNINGS itself. The second one matters
    // here. Node's deprecation warning about the `Stats` constructor (from one of alex's
    // dependencies) writes to STDERR ahead of the JSON report. Left in, it makes the captured
    // STDERR text `<warning>` then the JSON array, which json_decode() below rejects as invalid
    // JSON. The report is this process's only input, so Node's own diagnostics can go.
    // proc_open runs with $root as the cwd, so a relative file path stays right in the container.
    $process = proc_open(
        array_merge([$runAlex], $files),
        [1 => ['pipe', 'w'], 2 => ['pipe', 'w']],
        $pipes,
        $root,
    );
    if (false === $process) {
        fwrite(STDERR, "lint-prose-quality: could not run alex. Skipping the inclusive-language check\n");

        return [];
    }

    // vfile-reporter-json (like unified-engine's other bundled reporters) writes its report to
    // STDERR, by unified's own convention of keeping STDOUT free for piped file content. The
    // alex --help text does not say so. drainPipes() below reads both rather than assuming
    // which one has it. Draining them one at a time (`stream_get_contents($pipes[1])` in full,
    // then `$pipes[2]`) is the classic proc_open deadlock: past a few dozen files, alex's JSON
    // report exceeds the OS pipe buffer (~64KB), and it blocks trying to write the rest of it
    // to STDERR, which nothing is reading yet, because this process is still blocked reading
    // STDOUT to the end, which alex will not reach until it finishes writing STDERR. Both sides
    // wait on each other forever. drainPipes() reads whichever pipe has data as it arrives.
    [$stdout, $stderr] = drainPipes($pipes);
    fclose($pipes[1]);
    fclose($pipes[2]);
    $status = proc_close($process);

    // Exit 3 = run-alex.sh found no alex. Its own note says why and how to fix it.
    if (3 === $status) {
        fwrite(STDERR, "lint-prose-quality: " . trim($stderr) . ". Skipping the inclusive-language check\n");

        return [];
    }

    $decoded = json_decode($stdout, true);
    if (!\is_array($decoded)) {
        $decoded = json_decode($stderr, true);
    }
    if (!\is_array($decoded)) {
        fwrite(STDERR, "lint-prose-quality: alex did not return valid JSON. Skipping the inclusive-language check\n");

        return [];
    }

    $dropped = alexDroppedSources();
    $allowed = alexAllowedRuleIds();

    // vfile-reporter-json's own "path" field is relative to alex's cwd ($root). For a file
    // given as a relative path, that round-trips back to the same string runVale() used as its
    // key, but for an absolute one (a scratch file outside the repo, --file mode's own use
    // case) it comes back as a `../../../tmp/draft.md`-style relative traversal instead, which
    // would never match runVale()'s key for the same file and would print confusingly besides.
    // $decoded preserves input order (checked on alex's own behaviour, though undocumented),
    // so indexing into $files directly sidesteps that reformatting entirely.
    $orderedFiles = array_values($files);

    $byFile = [];
    /** @var array{path?: string, messages?: list<array<string, mixed>>} $fileResult */
    foreach ($decoded as $index => $fileResult) {
        $path = $orderedFiles[$index] ?? ($fileResult['path'] ?? null);
        if (!\is_string($path) || '' === $path) {
            continue;
        }

        $items = [];
        foreach ($fileResult['messages'] ?? [] as $message) {
            $source = (string) ($message['source'] ?? '');
            $ruleId = (string) ($message['ruleId'] ?? '');
            if (\in_array($source, $dropped, true) || \in_array($ruleId, $allowed, true)) {
                continue;
            }

            $items[] = [
                'Line' => (int) ($message['line'] ?? 0),
                'Check' => "Alex.{$ruleId}",
                'Message' => (string) ($message['reason'] ?? ''),
                'Match' => (string) ($message['actual'] ?? ''),
            ];
        }

        if ([] !== $items) {
            $byFile[$path] = $items;
        }
    }

    return $byFile;
}

/**
 * Combines two $byFile-shaped arrays (runVale()'s and runAlex()'s) into one, concatenating
 * findings for a path present in both rather than letting the second array's assignment
 * drop the first one's without a word.
 *
 * @param array<string, list<array{Line: int, Check: string, Message: string, Match: string}>> $a
 * @param array<string, list<array{Line: int, Check: string, Message: string, Match: string}>> $b
 *
 * @return array<string, list<array{Line: int, Check: string, Message: string, Match: string}>>
 */
function mergeByFile(array $a, array $b): array
{
    foreach ($b as $path => $items) {
        $a[$path] = array_merge($a[$path] ?? [], $items);
    }

    return $a;
}

/**
 * One finding's baseline key: `path<TAB>check<TAB>hash of the line's text`. The hash
 * collapses whitespace first, so a line that keeps its words keeps its key.
 *
 * @param list<string>                                                   $lines the file's lines
 * @param array{Line: int, Check: string, Message: string, Match: string} $it
 */
function baselineKey(string $path, array $lines, array $it): string
{
    $text = preg_replace('/\s+/', ' ', trim($lines[$it['Line'] - 1] ?? '')) ?? '';

    return $path . "\t" . $it['Check'] . "\t" . substr(sha1($text), 0, 16);
}

/**
 * The scratch copy of each staged file, keyed by the file's path in the repo. `--staged` sets
 * it once. fileLines() reads a path's copy when it has one, so the baseline keys and the report
 * read the staged text, not the working tree.
 *
 * @param array<string, string>|null $set
 *
 * @return array<string, string>
 */
function stagedCopies(?array $set = null): array
{
    static $copies = [];
    if (null !== $set) {
        $copies = $set;
    }

    return $copies;
}

/**
 * Writes the staged blob of each path in $paths to $scratchRoot/<path>, so the copy keeps the
 * path's extension and Vale picks the same `.vale.ini` section for it. A path that the index
 * records as a symlink (mode 120000) gets no copy, for the reason isSymlinkedIn() gives.
 *
 * @param list<string> $paths
 *
 * @return array<string, string> scratch copy path, keyed by repo path
 */
function writeStagedCopies(string $scratchRoot, array $paths): array
{
    $copies = [];
    foreach ($paths as $path) {
        $entry = trim(ste100Run(['git', 'ls-files', '--stage', '--', $path]));
        if ('' === $entry || str_starts_with($entry, '120000 ')) {
            continue;
        }

        $copy = $scratchRoot . '/' . $path;
        if (!is_dir(\dirname($copy)) && !mkdir(\dirname($copy), 0o700, true)) {
            fwrite(STDERR, "lint-prose-quality: could not make a scratch directory for {$path}\n");

            exit(2);
        }
        file_put_contents($copy, ste100Run(['git', 'cat-file', 'blob', ':' . $path]));
        $copies[$path] = $copy;
    }

    return $copies;
}

/** Deletes $dir and everything below it. */
function removeTree(string $dir): void
{
    if (!is_dir($dir) || is_link($dir)) {
        return;
    }
    foreach (scandir($dir) ?: [] as $name) {
        if ('.' === $name || '..' === $name) {
            continue;
        }
        $child = $dir . '/' . $name;
        is_dir($child) && !is_link($child) ? removeTree($child) : unlink($child);
    }
    rmdir($dir);
}

/**
 * @return list<string>
 */
function fileLines(string $root, string $path): array
{
    $readPath = stagedCopies()[$path] ?? (str_starts_with($path, '/') ? $path : $root . '/' . $path);

    return explode("\n", (string) file_get_contents($readPath));
}

/**
 * Every finding's baseline key, with a count.
 *
 * @param array<string, list<array{Line: int, Check: string, Message: string, Match: string}>> $byFile
 *
 * @return array<string, int>
 */
function baselineKeys(string $root, array $byFile): array
{
    $keys = [];
    foreach ($byFile as $path => $items) {
        $lines = fileLines($root, $path);
        foreach ($items as $it) {
            $key = baselineKey($path, $lines, $it);
            $keys[$key] = ($keys[$key] ?? 0) + 1;
        }
    }
    ksort($keys);

    return $keys;
}

/**
 * @param array<string, int> $keys
 */
function writeBaseline(string $file, array $keys): void
{
    $out = "# Prose findings this repo already had. See lint-prose-quality.php's docblock.\n"
        . "# Regenerate with the same scope flags as the check, plus --write-baseline <this file>.\n";
    foreach ($keys as $key => $count) {
        $out .= $count . "\t" . $key . "\n";
    }
    file_put_contents($file, $out);
}

/**
 * @return array<string, int>|null null when PHP cannot read the file
 */
function readBaseline(string $file): ?array
{
    if (!is_file($file)) {
        return null;
    }
    $keys = [];
    foreach (explode("\n", (string) file_get_contents($file)) as $line) {
        if ('' === $line || str_starts_with($line, '#')) {
            continue;
        }
        $parts = explode("\t", $line, 2);
        if (2 === \count($parts) && ctype_digit($parts[0])) {
            $keys[$parts[1]] = ($keys[$parts[1]] ?? 0) + (int) $parts[0];
        }
    }

    return $keys;
}

// --- run ---------------------------------------------------------------------

// Not `dirname(__DIR__)`: a consuming repo symlinks this script into its `bin/` (the
// canonical copy lives in the agent-standards submodule, at tools/vale/), and PHP resolves
// __FILE__/__DIR__ through a symlink to the *real* path, so dirname(__DIR__) would land one
// level higher than tools/vale/ inside the submodule, not at the consuming repo's root. `git
// rev-parse --show-toplevel` reads the actual working tree instead, which is symlink-proof
// and cwd-proof alike.
$root = trim(ste100Run(['git', 'rev-parse', '--show-toplevel']));
if ('' === $root) {
    fwrite(STDERR, "lint-prose-quality: not inside a git working tree. Nothing to check\n");

    exit(2);
}
chdir($root);

$mode = 'diff';
$explicitBase = null;
$explicitFile = null;
$code = false;
$staged = false;
$annotate = false;
$baselineFile = null;
$writeBaselineFile = null;

$args = $_SERVER['argv'];
array_shift($args);
while ([] !== $args) {
    $arg = array_shift($args);
    if ('--all' === $arg) {
        $mode = 'all';
    } elseif ('--file' === $arg) {
        $mode = 'file';
        $explicitFile = array_shift($args);
    } elseif (str_starts_with($arg, '--file=')) {
        $mode = 'file';
        $explicitFile = substr($arg, \strlen('--file='));
    } elseif ('--base' === $arg) {
        $explicitBase = array_shift($args);
    } elseif (str_starts_with($arg, '--base=')) {
        $explicitBase = substr($arg, \strlen('--base='));
    } elseif ('--code' === $arg) {
        $code = true;
    } elseif ('--staged' === $arg) {
        $staged = true;
    } elseif ('--annotate' === $arg) {
        $annotate = true;
    } elseif ('--baseline' === $arg) {
        $baselineFile = array_shift($args);
    } elseif (str_starts_with($arg, '--baseline=')) {
        $baselineFile = substr($arg, \strlen('--baseline='));
    } elseif ('--write-baseline' === $arg) {
        $writeBaselineFile = array_shift($args);
    } elseif (str_starts_with($arg, '--write-baseline=')) {
        $writeBaselineFile = substr($arg, \strlen('--write-baseline='));
    } else {
        fwrite(STDERR, "lint-prose-quality: unknown argument '{$arg}'\n");

        exit(2);
    }
}

if ($staged && 'diff' !== $mode) {
    fwrite(STDERR, "lint-prose-quality: --staged works only with the diff mode (--base), not with --all or --file\n");

    exit(2);
}

/** @var array<string, list<array{Line: int, Check: string, Message: string, Match: string}>> */
$byFile = [];
$filesChecked = 0;

if ('all' === $mode) {
    $mdFiles = everyInScopeFile($root);
    $files = $mdFiles;
    $scopeMsg = '**/*.md';
    if ($code) {
        $files = array_merge($files, everyCodeFile($root));
        $scopeMsg .= ', plus source-code comments (' . implode(', ', array_map(
            static fn (string $ext): string => "*.{$ext}",
            codeExtensions(),
        )) . ')';
    }
    echo "lint-prose-quality: whole-tree audit ({$scopeMsg})\n";

    $filesChecked = \count($files);
    // alex only ever runs over $mdFiles, not the --code-widened source files. See runAlex()'s
    // own docblock for why.
    $byFile = mergeByFile(runVale($root, $files), runAlex($root, $mdFiles));
    $byFile = array_filter($byFile, static fn (array $items): bool => [] !== $items);
} elseif ('file' === $mode) {
    if (null === $explicitFile || '' === $explicitFile) {
        fwrite(STDERR, "lint-prose-quality: --file needs a path\n");

        exit(2);
    }

    $resolved = str_starts_with($explicitFile, '/') ? $explicitFile : $root . '/' . $explicitFile;
    if (!is_file($resolved)) {
        fwrite(STDERR, "lint-prose-quality: --file {$explicitFile} does not exist\n");

        exit(2);
    }

    // Vale reads only the extensions `.vale.ini` names, and skips every other file with no
    // finding and exit 0. A skill that drafts a body into `notes.txt` got a false green that way.
    // Vale reads plain text (`.txt`, `.text`, or no extension) as Markdown through a scratch `.md`
    // copy. The script refuses any other extension Vale will not read. It does not pass it.
    $ext = strtolower(pathinfo($resolved, PATHINFO_EXTENSION));
    $scratch = null;
    if (\in_array($ext, ['txt', 'text', ''], true)) {
        $scratch = sys_get_temp_dir() . '/lint-prose-quality-' . bin2hex(random_bytes(6)) . '.md';
        if (!copy($resolved, $scratch)) {
            fwrite(STDERR, "lint-prose-quality: could not copy {$explicitFile} to a scratch .md file\n");

            exit(2);
        }
    } elseif ('md' !== $ext && !codeInScope($resolved)) {
        fwrite(STDERR, "lint-prose-quality: --file {$explicitFile}: Vale doesn't read .{$ext} files, so this would pass "
            . "with no check. Use a .md, .txt, or source-code file.\n");

        exit(2);
    }

    $asNote = null === $scratch ? '' : ', read as Markdown';
    echo "lint-prose-quality: checking {$explicitFile} in full (--file mode{$asNote})\n";

    $filesChecked = 1;
    $target = $scratch ?? $resolved;
    $byFile = mergeByFile(runVale($root, [$target]), runAlex($root, [$target]));
    $byFile = array_filter($byFile, static fn (array $items): bool => [] !== $items);
    if (null !== $scratch) {
        // Report on the file the caller named, not the scratch copy. The two hold the same
        // lines, so the snippet printed below still reads correctly.
        $byFile = [] === $byFile ? [] : [$resolved => array_merge(...array_values($byFile))];
        unlink($scratch);
    }
} else {
    $base = resolveBase($explicitBase);
    if (null === $base) {
        fwrite(STDERR, "lint-prose-quality: could not resolve a base ref to diff against (tried --base, "
            . "BASE_SHA, BASE_REF, origin/main, main).\n");
        fwrite(STDERR, "             Pass --base <ref>, or --all to audit every in-scope file regardless.\n");

        exit(2);
    }

    $scopeNote = $code ? ' (docs plus source-code comments)' : '';
    $stagedNote = $staged ? ', staged content only' : '';
    echo "lint-prose-quality: diff-scoped against {$base}{$scopeNote} (checking only prose this change adds{$stagedNote})\n";

    // Diff the merge base with the working tree, not `{$base}...HEAD`. See the `--base` part
    // of the file docblock for why.
    // During a merge, add each MERGE_HEAD. See the merge paragraph of the file docblock.
    $since = trim(ste100Run(array_merge(['git', 'merge-base', $base, 'HEAD'], mergeInHeads())));
    if ('' === $since) {
        fwrite(STDERR, "lint-prose-quality: {$base} and HEAD share no merge base.\n");

        exit(2);
    }
    $cached = $staged ? ['--cached'] : [];
    $changed = explode("\n", trim(ste100Run(array_merge(['git', 'diff', '--name-only', '--diff-filter=AM'], $cached, [$since]))));
    $changed = array_values(array_filter(
        $changed,
        static fn (string $p): bool => '' !== $p && (inScope($p) || ($code && codeInScope($p))),
    ));

    /** @var array<string, array<int, true>> $addedByPath */
    $addedByPath = [];
    foreach ($changed as $path) {
        $added = addedLineNumbers($since, $path, $staged);
        if ([] !== $added) {
            $addedByPath[$path] = array_fill_keys($added, true);
        }
    }

    // With --staged, Vale and alex read a scratch copy of each staged blob, not the working
    // tree. $readAs maps each repo path to the file the checkers read. The findings come back
    // keyed by that file, so the loop below keys them by the repo path again.
    $readAs = array_combine(array_keys($addedByPath), array_keys($addedByPath));
    if ($staged && [] !== $addedByPath) {
        $scratchRoot = sys_get_temp_dir() . '/lint-prose-quality-staged-' . bin2hex(random_bytes(6));
        register_shutdown_function(static fn () => removeTree($scratchRoot));
        $readAs = writeStagedCopies($scratchRoot, array_keys($addedByPath));
        $addedByPath = array_intersect_key($addedByPath, $readAs);
        stagedCopies($readAs);
    }
    $filesChecked = \count($addedByPath);

    if ([] !== $addedByPath) {
        $paths = array_values($readAs);
        $repoPathOf = array_flip($readAs);
        // alex only ever runs over the ASD-STE100-scoped subset, not the --code-widened
        // source files. See runAlex()'s own docblock for why.
        $mdPaths = array_values(array_filter($paths, 'inScope'));
        $combined = [];
        foreach (mergeByFile(runVale($root, $paths), runAlex($root, $mdPaths)) as $readPath => $items) {
            $combined[$repoPathOf[$readPath] ?? $readPath] = $items;
        }

        foreach ($combined as $path => $items) {
            if (!isset($addedByPath[$path])) {
                continue;
            }
            $wanted = $addedByPath[$path];
            $filtered = array_values(array_filter($items, static fn (array $it): bool => isset($wanted[$it['Line']])));
            if ([] !== $filtered) {
                $byFile[$path] = $filtered;
            }
        }
    }
}

if (null !== $writeBaselineFile) {
    $keys = baselineKeys($root, $byFile);
    writeBaseline($writeBaselineFile, $keys);
    printf("lint-prose-quality: wrote %d finding(s) to %s.\n", array_sum($keys), $writeBaselineFile);

    exit(0);
}

if (null !== $baselineFile) {
    $known = readBaseline($baselineFile);
    if (null === $known) {
        fwrite(STDERR, "lint-prose-quality: --baseline {$baselineFile} does not exist\n");

        exit(2);
    }
    // Drop each finding the baseline still has a count for. Each finding that stays is new.
    $remaining = $known;
    $suppressed = 0;
    foreach ($byFile as $path => $items) {
        $lines = fileLines($root, $path);
        $kept = [];
        foreach ($items as $it) {
            $key = baselineKey($path, $lines, $it);
            if (($remaining[$key] ?? 0) > 0) {
                --$remaining[$key];
                ++$suppressed;
            } else {
                $kept[] = $it;
            }
        }
        if ([] === $kept) {
            unset($byFile[$path]);
        } else {
            $byFile[$path] = $kept;
        }
    }
    $gone = array_sum($remaining);
    printf("lint-prose-quality: %d baselined finding(s) don't block.", $suppressed);
    if ($gone > 0) {
        printf(" %d baseline entr%s no longer found. Regenerate %s to shrink it.", $gone, 1 === $gone ? 'y is' : 'ies are', $baselineFile);
    }
    echo "\n";
}

if ([] === $byFile) {
    printf("lint-prose-quality: %d file(s) checked, no ASD-STE100 word or semicolon violations.\n", $filesChecked);

    exit(0);
}

// Zero-tolerance: every finding this script reports blocks the build. Nothing here is
// advisory-only any more. A hit from ASD-STE100, the vendored Microsoft/Readability styles,
// or alex is a violation to fix, not a note to read and weigh. (alexDroppedSources() and
// alexAllowedRuleIds() still filter out zero-signal noise before a finding ever reaches this
// point. That is not a blocking or advisory tier, it is not reporting the finding at all.)
$violationCount = 0;
fwrite(STDOUT, "\n");
foreach ($byFile as $path => $items) {
    $lines = fileLines($root, $path);
    foreach ($items as $it) {
        ++$violationCount;
        $snippet = trim($lines[$it['Line'] - 1] ?? '');
        fwrite(STDOUT, sprintf("%s:%d: %s\n  %s\n\n", $path, $it['Line'], $it['Message'], $snippet));

        // GitHub/Forgejo Actions workflow-command syntax: a `::error file=…,line=…::…` line
        // makes the runner attach this as an inline annotation on the file, not just a line
        // buried in the job log. `--annotate` is the loud mode a CI job opts into,
        // left off by default since it is meaningless noise outside a workflow's own log parser.
        if ($annotate) {
            $annotationMessage = str_replace(["\r", "\n", '%'], ['', ' ', '%25'], $it['Message']);
            fwrite(STDOUT, sprintf("::error file=%s,line=%d::%s\n", $path, $it['Line'], $annotationMessage));
        }
    }
}

fwrite(STDOUT, <<<TEXT
    {$violationCount} prose violation(s) across {$filesChecked} file(s) checked (ASD-STE100,
    Microsoft, Readability, and alex findings all block. See .claude/agent-standards/docs/Topics/ASD-STE100.md
    and this script's own docblock).

    TEXT);

exit(1);
