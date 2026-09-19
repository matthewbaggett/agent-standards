#!/usr/bin/env php
<?php

declare(strict_types=1);

/**
 * Canonical copy: agent-standards/tools/vale/lint-ste100.php. Symlink this file, and .vale.ini
 * (agent-standards/tools/vale/vale.ini), into a consuming project as `bin/lint-ste100.php` and
 * `.vale.ini` respectively — see agent-standards/README.md's "Requirements on the consuming
 * project". The canonical style rules live alongside it, at tools/vale/styles/, and never need
 * copying into the consuming project at all: the shared `vale.ini` points `StylesPath` straight
 * into this submodule.
 *
 * Enforces the mechanical half of ASD-STE100 (docs/Topics/ASD-STE100.md, in this same
 * submodule): the "words to avoid" substitution table, and "no semicolons" — over
 * docs/**\/*.md, CLAUDE.md, README.md, skills/*\/SKILL.md and commands/*.md, the scope
 * ASD-STE100.md's own "Scope" section names. It also surfaces two vendored community Vale
 * packages, Microsoft and Readability, as advisory-only extra coverage — see the "Blocking vs
 * advisory" section below for why they never fail the build.
 *
 * `--code` widens that scope to source-code comments (see its own usage note below) — opt-in,
 * because a repo that has not read its comments against ASD-STE100 before should not have them
 * suddenly gate CI the first time someone adds `--code` to a diff-scoped run elsewhere.
 *
 * The word matching itself is Vale (github.com/errata-ai/vale), not a hand-rolled regex,
 * configured by the shared .vale.ini, with the actual rules in tools/vale/styles/ASD-STE100/.
 * Vale is Markdown-aware on its own: fenced code, inline code spans, link destinations, and —
 * importantly — table *cells* are parsed as what they are, not skipped wholesale the way a
 * naive "any line with a `|` is data" heuristic would. A hand-rolled first pass at this script
 * (in its originating project) did exactly that and silently missed hundreds of genuine
 * semicolons sitting in a schema-reference doc's own table cells, which were prose, just
 * formatted densely — a mistake worth knowing about before reaching for the same shortcut
 * again. This script's own job is only the diff-scoping below. The checking is Vale's.
 *
 * Sentence length, noun-cluster length, passive voice, and the rest of ASD-STE100's rule table
 * are real writing judgement, not something a style rule enforces without drowning the signal
 * in false positives — a project whose own docs lean on long, information-dense sentences on
 * purpose (em-dash-linked asides, this file's own docblock included) will find a sentence-length
 * rule flags constantly. What is left — the word-substitution table and the semicolon rule — is
 * unambiguous, has one clear fix, and is what tools/vale/styles/ASD-STE100/ checks. Two entries
 * from the table are left out of it on purpose:
 *   - "since" (to mean "because") isn't checked: telling its causal sense from its ordinary
 *     temporal one ("since Tuesday") needs reading the sentence, not matching it.
 *   - "terminate" isn't checked: it collides with "terminate" as a Technical Verb (ASD-STE100.md's
 *     own carve-out) more often than with the general dictionary sense the table means to
 *     replace with "stop"/"end" — TLS termination, container/process termination — in enough of
 *     the projects this style was measured against that it would be mostly noise.
 *
 * "New and edited prose follows these rules now. A full rewrite of existing docs isn't required
 * today" (ASD-STE100.md's Scope section) is why this is diff-scoped by default: it checks only
 * the lines a change *adds*, not a touched file's pre-existing prose. `--all` is the whole-tree
 * audit, for a manual sweep (`/audit-docs`) — not run by CI or by a git hook.
 *
 * `--file <path>` is a third mode, for a skill that drafts tracker prose (an issue body, a PR
 * body, a comment) into a scratch file before handing it to `tea`. That file is never part of
 * this repo's tracked tree, so it can't be reached by `--base`'s git diff or by `--all`'s
 * directory walk — `--file` checks exactly the one path given, in full, against the same
 * ASD-STE100 rules, and reports the same blocking/advisory split. A skill's own phase for
 * writing a body to a file gains one more step this way: write it, lint it with `--file`, fix
 * what's blocking, then pass it to `tea`.
 *
 * Blocking vs advisory: only a `Check` beginning `ASD-STE100.` affects the exit code. Everything
 * from `Microsoft.*`/`Readability.*` prints but never fails the build — the same "a hit is a
 * lead a human confirms, not an instruction" stance a project might already take for its own
 * advisory-only checks. Both packages are tuned to their own house style, not any one consuming
 * project's — measured against one real project's docs, `Microsoft.Dashes` alone flagged over
 * 2,000 of that project's own deliberate spaced em-dashes, which is proof enough that treating
 * either package as a gate would enforce a style the project never chose.
 *
 * Usage:
 *   bin/lint-ste100.php [--base <ref>] [--all] [--file <path>] [--code] [--annotate]
 *
 *   --base <ref>   Diff against this git ref. Check only lines added since it.
 *                  Default: origin/main (falls back to main).
 *   --all          Whole-tree: check every line of every in-scope file, regardless of history.
 *   --file <path>  Check this one file in full, in or out of the repo's own scope — for a
 *                  scratch file a skill drafted (an issue/PR/comment body) before submitting it.
 *   --code         Widen scope to source-code comments too (`.vale.ini`'s code-extension
 *                  section — php/js/mjs/cjs/ts/go/py/rb by default, not `sh`, since Vale can't
 *                  extract comments from it), on top of whichever of
 *                  --base/--all is in effect. Tracked files are found with `git ls-files`, so
 *                  this respects .gitignore the same way the rest of the repo does. Off by
 *                  default: ASD-STE100.md's own "Scope" section names docs/CLAUDE.md/README/
 *                  skills/commands as what this standard covers day to day, and most repos'
 *                  source comments were never written to it — this flag is for a repo that
 *                  has opted in, not a silent scope change for everyone already using --all.
 *   --annotate     Also print each blocking violation as a `::error file=…,line=…::…` line
 *                  (the GitHub/Forgejo Actions workflow-command format), so it surfaces as an
 *                  inline annotation on the file instead of only in the raw job log.
 *
 * Exit 0 = no ASD-STE100 violation (Microsoft/Readability notes, if any, are advisory only).
 * Exit 1 = at least one ASD-STE100 violation. Exit 2 = could not perform the check.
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
 * Whether $path is in ASD-STE100's scope for this repo: CLAUDE.md, README.md, docs/**\/*.md,
 * skills/*\/SKILL.md, commands/*.md — exactly what ASD-STE100.md's own "Scope" section names.
 */
function inScope(string $path): bool
{
    if ('CLAUDE.md' === $path || 'README.md' === $path) {
        return true;
    }
    if (str_starts_with($path, 'docs/') && str_ends_with($path, '.md')) {
        return true;
    }
    if (1 === preg_match('#^skills/[^/]+/SKILL\.md$#', $path)) {
        return true;
    }

    return str_starts_with($path, 'commands/') && str_ends_with($path, '.md');
}

/** @return list<string> every in-scope path that exists in the working tree, for --all. */
function everyInScopeFile(string $root): array
{
    $files = [];
    foreach (['CLAUDE.md', 'README.md'] as $candidate) {
        if (is_file($root . '/' . $candidate)) {
            $files[] = $candidate;
        }
    }

    $docsRoot = $root . '/docs';
    if (is_dir($docsRoot)) {
        $walker = new RecursiveIteratorIterator(new RecursiveDirectoryIterator($docsRoot, FilesystemIterator::SKIP_DOTS));
        /** @var SplFileInfo $file */
        foreach ($walker as $file) {
            if ($file->isFile() && str_ends_with($file->getFilename(), '.md')) {
                $files[] = 'docs' . substr($file->getPathname(), \strlen($docsRoot));
            }
        }
    }

    $skillsRoot = $root . '/skills';
    if (is_dir($skillsRoot)) {
        foreach (glob($skillsRoot . '/*/SKILL.md') ?: [] as $path) {
            $files[] = 'skills' . substr($path, \strlen($skillsRoot));
        }
    }

    $commandsRoot = $root . '/commands';
    if (is_dir($commandsRoot)) {
        foreach (glob($commandsRoot . '/*.md') ?: [] as $path) {
            $files[] = 'commands' . substr($path, \strlen($commandsRoot));
        }
    }

    sort($files);

    return $files;
}

/**
 * The extensions `--code` widens scope to, in sync with `.vale.ini`'s
 * `[*.{php,js,mjs,cjs,ts,go,py,rb}]` section — Vale only extracts comments for a file whose
 * extension has a matching section there, so adding one to this list without the other either
 * lints nothing (missing from `.vale.ini`) or walks files Vale silently skips (missing here).
 * `sh` is deliberately not in this list — see `.vale.ini`'s comment on its own `sh`-less section.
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
 * Line numbers (1-indexed, in the new file) added by $base...HEAD for $path. `-U0` reports only
 * changed lines, none of context, so every `+` line advances the running new-file line counter
 * that each `@@ -a,b +c,d @@` hunk header seeds, and every `-` line is skipped without advancing
 * it — it names a line that no longer exists in the new file.
 *
 * @return list<int>
 */
function addedLineNumbers(string $base, string $path): array
{
    $diff = ste100Run(['git', 'diff', '-U0', "{$base}...HEAD", '--', $path]);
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

/**
 * Runs Vale over $files (relative to $root, which is also where .vale.ini lives) and returns its
 * findings, keyed by the same relative path. Vale's own exit code is non-zero whenever it finds
 * anything — that is its normal "I ran and found issues" result, not a failure to run it, so only
 * a stdout that isn't the JSON array Vale always emits (even for a clean run: `{}`) means it
 * didn't run at all.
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

    $process = proc_open(
        array_merge(['vale', '--config', '.vale.ini', '--output=JSON'], $files),
        [1 => ['pipe', 'w'], 2 => ['pipe', 'w']],
        $pipes,
        $root,
    );
    if (false === $process) {
        fwrite(STDERR, "lint-ste100: could not run vale — is it installed? (mise install vale)\n");

        exit(2);
    }

    $stdout = stream_get_contents($pipes[1]) ?: '';
    $stderr = stream_get_contents($pipes[2]) ?: '';
    fclose($pipes[1]);
    fclose($pipes[2]);
    proc_close($process);

    $decoded = json_decode($stdout, true);
    if (!\is_array($decoded)) {
        fwrite(STDERR, "lint-ste100: vale did not return valid JSON — is it installed and is .vale.ini valid?\n");
        fwrite(STDERR, $stderr);

        exit(2);
    }

    /** @var array<string, list<array{Line: int, Check: string, Message: string, Match: string}>> $decoded */
    return $decoded;
}

// --- run ---------------------------------------------------------------------

// Not `dirname(__DIR__)`: this script is symlinked into a consuming repo's `bin/` (its
// canonical copy lives in the agent-standards submodule, at tools/vale/), and PHP resolves
// __FILE__/__DIR__ through a symlink to the *real* path — dirname(__DIR__) would land one
// level above tools/vale/ inside the submodule, not at the consuming repo's root. `git
// rev-parse --show-toplevel` reads the actual working tree instead, which is symlink-proof
// and cwd-proof alike.
$root = trim(ste100Run(['git', 'rev-parse', '--show-toplevel']));
if ('' === $root) {
    fwrite(STDERR, "lint-ste100: not inside a git working tree — nothing to check\n");

    exit(2);
}
chdir($root);

$mode = 'diff';
$explicitBase = null;
$explicitFile = null;
$code = false;
$annotate = false;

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
    } elseif ('--annotate' === $arg) {
        $annotate = true;
    } else {
        fwrite(STDERR, "lint-ste100: unknown argument '{$arg}'\n");

        exit(2);
    }
}

/** @var array<string, list<array{Line: int, Check: string, Message: string, Match: string}>> */
$byFile = [];
$filesChecked = 0;

if ('all' === $mode) {
    $files = everyInScopeFile($root);
    $scopeMsg = 'docs/**/*.md, CLAUDE.md, README.md, skills/*/SKILL.md, commands/*.md';
    if ($code) {
        $files = array_merge($files, everyCodeFile($root));
        $scopeMsg .= ', plus source-code comments (' . implode(', ', array_map(
            static fn (string $ext): string => "*.{$ext}",
            codeExtensions(),
        )) . ')';
    }
    echo "lint-ste100: whole-tree audit ({$scopeMsg})\n";

    $filesChecked = \count($files);
    $byFile = array_filter(runVale($root, $files), static fn (array $items): bool => [] !== $items);
} elseif ('file' === $mode) {
    if (null === $explicitFile || '' === $explicitFile) {
        fwrite(STDERR, "lint-ste100: --file needs a path\n");

        exit(2);
    }

    $resolved = str_starts_with($explicitFile, '/') ? $explicitFile : $root . '/' . $explicitFile;
    if (!is_file($resolved)) {
        fwrite(STDERR, "lint-ste100: --file {$explicitFile} does not exist\n");

        exit(2);
    }

    echo "lint-ste100: checking {$explicitFile} in full (--file mode)\n";

    $filesChecked = 1;
    $byFile = array_filter(runVale($root, [$resolved]), static fn (array $items): bool => [] !== $items);
} else {
    $base = resolveBase($explicitBase);
    if (null === $base) {
        fwrite(STDERR, "lint-ste100: could not resolve a base ref to diff against (tried --base, "
            . "BASE_SHA, BASE_REF, origin/main, main).\n");
        fwrite(STDERR, "             Pass --base <ref>, or --all to audit every in-scope file regardless.\n");

        exit(2);
    }

    $scopeNote = $code ? ' (docs plus source-code comments)' : '';
    echo "lint-ste100: diff-scoped against {$base}{$scopeNote} (checking only prose this change adds)\n";

    $changed = explode("\n", trim(ste100Run(['git', 'diff', '--name-only', '--diff-filter=AM', "{$base}...HEAD"])));
    $changed = array_values(array_filter(
        $changed,
        static fn (string $p): bool => '' !== $p && (inScope($p) || ($code && codeInScope($p))),
    ));

    /** @var array<string, array<int, true>> $addedByPath */
    $addedByPath = [];
    foreach ($changed as $path) {
        $added = addedLineNumbers($base, $path);
        if ([] !== $added) {
            $addedByPath[$path] = array_fill_keys($added, true);
        }
    }
    $filesChecked = \count($addedByPath);

    if ([] !== $addedByPath) {
        foreach (runVale($root, array_keys($addedByPath)) as $path => $items) {
            $wanted = $addedByPath[$path];
            $filtered = array_values(array_filter($items, static fn (array $it): bool => isset($wanted[$it['Line']])));
            if ([] !== $filtered) {
                $byFile[$path] = $filtered;
            }
        }
    }
}

if ([] === $byFile) {
    printf("lint-ste100: %d file(s) checked, no ASD-STE100 word or semicolon violations.\n", $filesChecked);

    exit(0);
}

$isBlocking = static fn (array $it): bool => str_starts_with($it['Check'], 'ASD-STE100.');

$blockingCount = 0;
$advisoryCount = 0;
fwrite(STDOUT, "\n");
foreach ($byFile as $path => $items) {
    $readPath = str_starts_with($path, '/') ? $path : $root . '/' . $path;
    $lines = explode("\n", (string) file_get_contents($readPath));
    foreach ($items as $it) {
        $isBlocking($it) ? ++$blockingCount : ++$advisoryCount;
        $snippet = trim($lines[$it['Line'] - 1] ?? '');
        $tag = $isBlocking($it) ? '' : ' [advisory — does not fail the build]';
        fwrite(STDOUT, sprintf("%s:%d: %s%s\n  %s\n\n", $path, $it['Line'], $it['Message'], $tag, $snippet));

        // GitHub/Forgejo Actions workflow-command syntax: a `::error file=…,line=…::…` line
        // makes the runner attach this as an inline annotation on the file, not just a line
        // buried in the job log — `--annotate` is the "fail noisily" mode a CI job opts into,
        // left off by default since it's meaningless noise outside a workflow's own log parser.
        if ($annotate && $isBlocking($it)) {
            $annotationMessage = str_replace(["\r", "\n", '%'], ['', ' ', '%25'], $it['Message']);
            fwrite(STDOUT, sprintf("::error file=%s,line=%d::%s\n", $path, $it['Line'], $annotationMessage));
        }
    }
}

if ($advisoryCount > 0) {
    fwrite(STDOUT, <<<TEXT
        {$advisoryCount} advisory note(s) from the vendored Microsoft/Readability styles, above —
        never fail the build (see this script's own docblock for why); read and use your judgement.

        TEXT);
}

if (0 === $blockingCount) {
    printf(
        "lint-ste100: %d file(s) checked, no ASD-STE100 word or semicolon violations (%d advisory note(s) above).\n",
        $filesChecked,
        $advisoryCount,
    );

    exit(0);
}

fwrite(STDOUT, <<<TEXT
    {$blockingCount} ASD-STE100 violation(s) across {$filesChecked} file(s) checked.
    See .claude/agent-standards/docs/Topics/ASD-STE100.md — "Words to avoid, and a plain
    replacement", and "No semicolons" in the core writing rules.

    TEXT);

exit(1);
