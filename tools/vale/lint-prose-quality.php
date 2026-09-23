#!/usr/bin/env php
<?php

declare(strict_types=1);

/**
 * Canonical copy: agent-standards/tools/vale/lint-prose-quality.php. Symlink this file, and .vale.ini
 * (agent-standards/tools/vale/vale.ini), into a consuming project as `bin/lint-prose-quality.php` and
 * `.vale.ini` respectively — see agent-standards/README.md's "Requirements on the consuming
 * project". The canonical style rules live alongside it, at tools/vale/styles/, and never need
 * copying into the consuming project at all: the shared `vale.ini` points `StylesPath` straight
 * into this submodule.
 *
 * Enforces the mechanical half of ASD-STE100 (docs/Topics/ASD-STE100.md, in this same
 * submodule): the "words to avoid" substitution table, and "no semicolons" — over
 * docs/**\/*.md, CLAUDE.md, README.md, and skills/*\/SKILL.md plus commands/*.md at either the
 * repo root or under .claude/ (see SCOPE_PREFIXES) — the scope ASD-STE100.md's own "Scope"
 * section names. Content reached through a symlink is left out, because the repo the link points
 * into owns it and lints it already (see isSymlinkedIn()). It also surfaces two vendored
 * community Vale packages, Microsoft and Readability, as extra coverage.
 *
 * It also runs alex (github.com/get-alex/alex — retext-equality, retext-profanities) as a
 * third check for insensitive or inconsiderate language — race, gender, ableism, orientation.
 * Vale's own three styles cover word choice, sentence structure, and readability. None of them
 * read for bias. `--code` doesn't widen alex's scope: alex has no per-language comment
 * extractor the way Vale does, so running it over a whole source file would read code syntax as
 * prose. See ALEX_ALLOWED_RULE_IDS below for the false-positive cost measured against this
 * repo's own docs, and why those specific rule IDs and the profanity source are dropped
 * outright rather than reported.
 *
 * Zero-tolerance: every reported finding — ASD-STE100, Microsoft, Readability, or alex — blocks
 * the build. There is no advisory tier. A check that would only ever generate noise (measured,
 * not guessed) is dropped outright instead — see alexDroppedSources() and
 * alexAllowedRuleIds() — rather than reported and ignored.
 *
 * `--code` widens Vale's scope to source-code comments (see its own usage note below) —
 * opt-in, because a repo that has not read its comments against ASD-STE100 before should not
 * have them suddenly gate CI the first time someone adds `--code` to a diff-scoped run
 * elsewhere.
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
 * `--base` stays diff-scoped for a consuming project that wants a cheap PR check, or for a
 * manual look at just what a branch adds. This repo's own CI (`.github/workflows/ci.yml`) does
 * not use it: `ci.yml` runs `--all --code` on every PR and every push to `main`, so a file's
 * pre-existing prose is never exempt once it's tracked here. See ASD-STE100.md's Scope section
 * for the policy this enforces.
 *
 * `--file <path>` is a third mode, for a skill that drafts tracker prose (an issue body, a PR
 * body, a comment) into a scratch file before handing it to `tea`. That file is never part of
 * this repo's tracked tree, so it can't be reached by `--base`'s git diff or by `--all`'s
 * directory walk — `--file` checks exactly the one path given, in full, against the same rules.
 * A skill's own phase for writing a body to a file gains one more step this way: write it, lint
 * it with `--file`, fix every finding, then pass it to `tea`.
 *
 * Usage:
 *   bin/lint-prose-quality.php [--base <ref>] [--all] [--file <path>] [--code] [--annotate]
 *
 *   --base <ref>   Diff against this git ref. Check only lines added since it.
 *                  Default: origin/main (falls back to main).
 *   --all          Whole-tree: check every line of every in-scope file, regardless of history.
 *   --file <path>  Check this one file in full, in or out of the repo's own scope — for a
 *                  scratch file a skill drafted (an issue/PR/comment body) before submitting it.
 *                  A `.txt`, `.text`, or extensionless file is read as Markdown. Any other
 *                  extension that `.vale.ini` doesn't name exits 2, not a silent pass.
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
 * Exit 0 = no finding from ASD-STE100, Microsoft, Readability, or alex. Exit 1 = at least one
 * finding — every finding this script reports blocks. Exit 2 = could not perform the check.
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
 * Where a project keeps its slash commands and its skills. Two layouts are both normal, so both
 * are in scope, and a repo that uses one simply has no directory at the other prefix:
 *   - at the repo root — this repo's own layout, `skills/` and `commands/`.
 *   - under `.claude/` — every consuming project's layout, because that's where the harness
 *     reads them from.
 *
 * Before this list existed only the first was checked. A consuming project therefore linted every
 * doc it had and silently skipped every slash command and every skill it owned — `0 file(s)
 * checked` on a change that was one Markdown file of prose (FilingCabinet #89). Substituting
 * `.claude/` for the root prefix, rather than accepting both, would have moved the same failure
 * onto this repo instead of removing it.
 */
const SCOPE_PREFIXES = ['', '.claude/'];

/**
 * Whether $path is in ASD-STE100's scope for this repo: CLAUDE.md, README.md, docs/**\/*.md,
 * and — at either prefix in SCOPE_PREFIXES — skills/*\/SKILL.md and commands/*.md, exactly what
 * ASD-STE100.md's own "Scope" section names.
 */
function inScope(string $path): bool
{
    if ('CLAUDE.md' === $path || 'README.md' === $path) {
        return true;
    }
    if (str_starts_with($path, 'docs/') && str_ends_with($path, '.md')) {
        return true;
    }

    foreach (SCOPE_PREFIXES as $prefix) {
        $quoted = preg_quote($prefix, '#');
        if (1 === preg_match('#^' . $quoted . 'skills/[^/]+/SKILL\.md$#', $path)) {
            return true;
        }
        if (str_starts_with($path, $prefix . 'commands/') && str_ends_with($path, '.md')) {
            return true;
        }
    }

    return false;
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

    foreach (SCOPE_PREFIXES as $prefix) {
        $skillsRoot = $root . '/' . $prefix . 'skills';
        if (is_dir($skillsRoot)) {
            foreach (glob($skillsRoot . '/*/SKILL.md') ?: [] as $path) {
                if (isSymlinkedIn($path, $skillsRoot)) {
                    continue;
                }
                $files[] = $prefix . 'skills' . substr($path, \strlen($skillsRoot));
            }
        }

        $commandsRoot = $root . '/' . $prefix . 'commands';
        if (is_dir($commandsRoot)) {
            foreach (glob($commandsRoot . '/*.md') ?: [] as $path) {
                if (isSymlinkedIn($path, $commandsRoot)) {
                    continue;
                }
                $files[] = $prefix . 'commands' . substr($path, \strlen($commandsRoot));
            }
        }
    }

    sort($files);

    return array_values(array_unique($files));
}

/**
 * Whether $path is reached through a symlink at or below $root — the file itself being a symlink,
 * or sitting in a symlinked directory (`.claude/skills/triage-loop -> ../agent-standards/skills/
 * triage-loop`).
 *
 * Such a file belongs to whichever repo the link points into, normally this one, symlinked into a
 * consuming project so the two share one canonical copy. **A consuming project must not lint it.**
 * The owning repo lints it already, so a second pass reports the same findings twice, and it
 * reports them somewhere they cannot be fixed: the file is read-only from the consumer's side, and
 * a `--all` audit would fail on prose that project never wrote and cannot edit. `--all` is the
 * only mode that can reach one at all — git records a symlink as the link itself, so a diff never
 * names a path underneath one.
 *
 * `is_dir()` and `glob()` both follow symlinks and so cannot make this distinction on their own.
 * That is the point of checking here rather than relying on either.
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
        fwrite(STDERR, "lint-prose-quality: could not run vale — is it installed? (mise install vale)\n");

        exit(2);
    }

    $stdout = stream_get_contents($pipes[1]) ?: '';
    $stderr = stream_get_contents($pipes[2]) ?: '';
    fclose($pipes[1]);
    fclose($pipes[2]);
    proc_close($process);

    $decoded = json_decode($stdout, true);
    if (!\is_array($decoded)) {
        fwrite(STDERR, "lint-prose-quality: vale did not return valid JSON — is it installed and is .vale.ini valid?\n");
        fwrite(STDERR, $stderr);

        exit(2);
    }

    /** @var array<string, list<array{Line: int, Check: string, Message: string, Match: string}>> $decoded */
    return $decoded;
}

/**
 * alex's own retext-profanities module — "be careful, this might be profane in some cases" —
 * measured against every in-scope file in this repo (25 files) at the point this check was
 * added: 132 findings, all false positives (`dead`, `fire`, `kill`, `attack`, `trap`,
 * `execute`, `failure`, and the like — ordinary CI/security/git vocabulary, not profanity).
 * Zero of them were a real lead. That is not "advisory, read with judgement" — it is pure
 * noise with no signal in it, so this source is dropped outright rather than surfaced.
 *
 * @return list<string>
 */
function alexDroppedSources(): array
{
    return ['retext-profanities'];
}

/**
 * retext-equality rule IDs dropped for the same reason, measured the same way: each is a
 * generic English word this repo's docs use constantly in its ordinary, non-charged sense.
 * `just` alone was 73 of the 125 retext-equality findings across those same 25 files. `host`
 * (Docker/CI usage), `obvious`/`simple`/`clearly`/`easy` (condescension-adjacent, but about
 * tone, not bias, and already covered by Microsoft's own condescension rules where it
 * matters) made up nearly all of the rest. What is left after dropping these — three findings
 * across the whole corpus at the time of measurement, `dumb` and twice `invalid` — is exactly
 * the "a hit is a lead a human confirms" case advisory output is for.
 *
 * @return list<string>
 */
function alexAllowedRuleIds(): array
{
    return ['just', 'host-hostess', 'hostesses-hosts', 'obvious', 'simple', 'clearly', 'easy'];
}

/**
 * Reads a `proc_open()` process's stdout and stderr pipes to completion concurrently, so
 * neither one can deadlock the other — see runAlex()'s own comment at its call site for the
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
 * `Check: "Alex.<ruleId>"` and blocks the build like any other finding — see
 * alexDroppedSources()/alexAllowedRuleIds() above for the noise this drops before it ever
 * reaches that point.
 *
 * alex is optional, not a hard requirement like Vale: a project that has not yet run
 * `npm --prefix .../tools/alex ci` gets a note on STDERR and every other check still runs,
 * rather than the whole script exiting 2 the way a missing Vale install does.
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

    // __DIR__ is the resolved, real path (tools/vale/), not the consuming project's bin/ —
    // see the $root comment below for why that distinction matters here, in reverse: this
    // needs the submodule's own real location, not the caller's.
    $alexRoot = \dirname(__DIR__) . '/alex';
    $alexBin = $alexRoot . '/node_modules/.bin/alex';
    // alex's own reporter loader resolves a bare `--reporter=vfile-reporter-json` specifier
    // relative to the CURRENT WORKING DIRECTORY (proc_open below runs with $root as cwd, the
    // consuming project's root) — not relative to alex's own file, the way Node's ordinary
    // require/import resolution works. $root is never tools/alex/ itself, so the bare form
    // silently fails to resolve there every time ("Could not find reporter"), no matter how
    // correctly `npm --prefix tools/alex ci` installed it. An absolute path to the reporter's
    // own entry file sidesteps that resolution step entirely.
    $reporter = $alexRoot . '/node_modules/vfile-reporter-json/index.js';
    if (!is_file($alexBin) || !is_file($reporter)) {
        fwrite(
            STDERR,
            "lint-prose-quality: alex not installed (npm --prefix {$alexRoot} ci) — skipping the "
                . "inclusive-language check\n",
        );

        return [];
    }

    $env = getenv();
    // Any value skips alex's own "check npm for a newer release" background call — not the
    // fix for the deadlock this function guards against below, but worth not paying for the
    // network call on every run regardless.
    $env['NO_UPDATE_NOTIFIER'] = '1';
    // Node's own `fs.Stats constructor is deprecated` warning (unrelated to alex, from one of
    // its dependencies) writes straight to STDERR ahead of the JSON report the moment the
    // process starts, with no reporter/vfile hook to route it elsewhere — left in, it makes
    // the captured STDERR text `<warning>\n[{"path":...}]`, which json_decode() below rejects
    // outright as invalid JSON. This is a real Node runtime flag, not alex-specific, and
    // suppresses every deprecation warning, not just this one — acceptable here since this
    // process's only job is to parse the reporter's JSON, not to read Node's own diagnostics.
    $env['NODE_NO_WARNINGS'] = '1';

    $process = proc_open(
        array_merge([$alexBin, "--reporter={$reporter}"], $files),
        [1 => ['pipe', 'w'], 2 => ['pipe', 'w']],
        $pipes,
        $root,
        $env,
    );
    if (false === $process) {
        fwrite(STDERR, "lint-prose-quality: could not run alex — skipping the inclusive-language check\n");

        return [];
    }

    // vfile-reporter-json (like unified-engine's other bundled reporters) writes its report to
    // STDERR, by unified's own convention of keeping STDOUT free for piped file content — not
    // documented on alex's own --help, so drainPipes() below reads both rather than assuming
    // which one has it. Draining them one at a time (`stream_get_contents($pipes[1])` in full,
    // then `$pipes[2]`) is the classic proc_open deadlock: past a few dozen files, alex's JSON
    // report exceeds the OS pipe buffer (~64KB), and it blocks trying to write the rest of it
    // to STDERR — which nothing is reading yet, because this process is still blocked reading
    // STDOUT to EOF, which alex will not reach until it finishes writing STDERR. Both sides
    // wait on each other forever. drainPipes() reads whichever pipe has data as it arrives.
    [$stdout, $stderr] = drainPipes($pipes);
    fclose($pipes[1]);
    fclose($pipes[2]);
    proc_close($process);

    $decoded = json_decode($stdout, true);
    if (!\is_array($decoded)) {
        $decoded = json_decode($stderr, true);
    }
    if (!\is_array($decoded)) {
        fwrite(STDERR, "lint-prose-quality: alex did not return valid JSON — skipping the inclusive-language check\n");

        return [];
    }

    $dropped = alexDroppedSources();
    $allowed = alexAllowedRuleIds();

    // vfile-reporter-json's own "path" field is relative to alex's cwd ($root) — for a file
    // given as a relative path, that round-trips back to the same string runVale() used as its
    // key, but for an absolute one (a scratch file outside the repo, --file mode's own use
    // case) it comes back as a `../../../tmp/draft.md`-style relative traversal instead, which
    // would never match runVale()'s key for the same file and would print confusingly besides.
    // $decoded preserves input order (verified against alex's own behaviour, not documented),
    // so indexing against $files directly sidesteps that reformatting entirely.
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
 * silently drop the first's.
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

// --- run ---------------------------------------------------------------------

// Not `dirname(__DIR__)`: this script is symlinked into a consuming repo's `bin/` (its
// canonical copy lives in the agent-standards submodule, at tools/vale/), and PHP resolves
// __FILE__/__DIR__ through a symlink to the *real* path — dirname(__DIR__) would land one
// level above tools/vale/ inside the submodule, not at the consuming repo's root. `git
// rev-parse --show-toplevel` reads the actual working tree instead, which is symlink-proof
// and cwd-proof alike.
$root = trim(ste100Run(['git', 'rev-parse', '--show-toplevel']));
if ('' === $root) {
    fwrite(STDERR, "lint-prose-quality: not inside a git working tree — nothing to check\n");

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
        fwrite(STDERR, "lint-prose-quality: unknown argument '{$arg}'\n");

        exit(2);
    }
}

/** @var array<string, list<array{Line: int, Check: string, Message: string, Match: string}>> */
$byFile = [];
$filesChecked = 0;

if ('all' === $mode) {
    $mdFiles = everyInScopeFile($root);
    $files = $mdFiles;
    $scopeMsg = 'docs/**/*.md, CLAUDE.md, README.md, [.claude/]skills/*/SKILL.md, [.claude/]commands/*.md';
    if ($code) {
        $files = array_merge($files, everyCodeFile($root));
        $scopeMsg .= ', plus source-code comments (' . implode(', ', array_map(
            static fn (string $ext): string => "*.{$ext}",
            codeExtensions(),
        )) . ')';
    }
    echo "lint-prose-quality: whole-tree audit ({$scopeMsg})\n";

    $filesChecked = \count($files);
    // alex only ever runs over $mdFiles, not the --code-widened source files — see runAlex()'s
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
    // Plain text (`.txt`, `.text`, or no extension) is read as Markdown through a scratch `.md`
    // copy. Any other extension Vale won't read is refused, not passed.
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
        // Report against the file the caller named, not the scratch copy. The two hold the same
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
    echo "lint-prose-quality: diff-scoped against {$base}{$scopeNote} (checking only prose this change adds)\n";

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
        $paths = array_keys($addedByPath);
        // alex only ever runs over the ASD-STE100-scoped subset, not the --code-widened
        // source files — see runAlex()'s own docblock for why.
        $mdPaths = array_values(array_filter($paths, 'inScope'));
        $combined = mergeByFile(runVale($root, $paths), runAlex($root, $mdPaths));

        foreach ($combined as $path => $items) {
            $wanted = $addedByPath[$path];
            $filtered = array_values(array_filter($items, static fn (array $it): bool => isset($wanted[$it['Line']])));
            if ([] !== $filtered) {
                $byFile[$path] = $filtered;
            }
        }
    }
}

if ([] === $byFile) {
    printf("lint-prose-quality: %d file(s) checked, no ASD-STE100 word or semicolon violations.\n", $filesChecked);

    exit(0);
}

// Zero-tolerance: every finding this script reports blocks the build. Nothing here is
// advisory-only any more — a hit from ASD-STE100, the vendored Microsoft/Readability styles,
// or alex is a violation to fix, not a note to read and weigh. (alexDroppedSources() and
// alexAllowedRuleIds() still filter out zero-signal noise before a finding ever reaches this
// point — that's not a blocking/advisory tier, it's not reporting the finding at all.)
$violationCount = 0;
fwrite(STDOUT, "\n");
foreach ($byFile as $path => $items) {
    $readPath = str_starts_with($path, '/') ? $path : $root . '/' . $path;
    $lines = explode("\n", (string) file_get_contents($readPath));
    foreach ($items as $it) {
        ++$violationCount;
        $snippet = trim($lines[$it['Line'] - 1] ?? '');
        fwrite(STDOUT, sprintf("%s:%d: %s\n  %s\n\n", $path, $it['Line'], $it['Message'], $snippet));

        // GitHub/Forgejo Actions workflow-command syntax: a `::error file=…,line=…::…` line
        // makes the runner attach this as an inline annotation on the file, not just a line
        // buried in the job log — `--annotate` is the "fail noisily" mode a CI job opts into,
        // left off by default since it's meaningless noise outside a workflow's own log parser.
        if ($annotate) {
            $annotationMessage = str_replace(["\r", "\n", '%'], ['', ' ', '%25'], $it['Message']);
            fwrite(STDOUT, sprintf("::error file=%s,line=%d::%s\n", $path, $it['Line'], $annotationMessage));
        }
    }
}

fwrite(STDOUT, <<<TEXT
    {$violationCount} prose violation(s) across {$filesChecked} file(s) checked (ASD-STE100,
    Microsoft, Readability, and alex findings all block — see .claude/agent-standards/docs/Topics/ASD-STE100.md
    and this script's own docblock).

    TEXT);

exit(1);
