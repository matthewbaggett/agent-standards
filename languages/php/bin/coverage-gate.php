#!/usr/bin/env php
<?php

/**
 * Fails if a PHPUnit/ParaTest Clover XML report's line coverage drops below a threshold.
 *
 * Usage: php coverage-gate.php <clover.xml> [threshold]
 * Threshold defaults to 100 (percent), or $COVERAGE_GATE_MIN if set; the CLI arg wins over
 * the env var.
 */

$path = $argv[1] ?? null;
if ($path === null || !is_file($path)) {
    fwrite(STDERR, "coverage-gate: no Clover XML report at " . ($path ?? '(none given)') . "\n");
    exit(1);
}

$envMin = getenv('COVERAGE_GATE_MIN');
$threshold = (float) ($argv[2] ?? ($envMin !== false ? $envMin : 100));

libxml_use_internal_errors(true);
$xml = simplexml_load_file($path);
if ($xml === false) {
    fwrite(STDERR, "coverage-gate: couldn't parse $path as XML\n");
    exit(1);
}

$projectMetrics = $xml->xpath('/coverage/project/metrics');
if ($projectMetrics === false || count($projectMetrics) === 0) {
    fwrite(STDERR, "coverage-gate: no <project><metrics> node in $path — is this a Clover report?\n");
    exit(1);
}

$metrics = $projectMetrics[0];
$statements = (int) $metrics['statements'];
$coveredStatements = (int) $metrics['coveredstatements'];

if ($statements === 0) {
    fwrite(STDERR, "coverage-gate: no statements found in $path — nothing was measured\n");
    exit(1);
}

$percent = $coveredStatements / $statements * 100;

printf(
    "coverage-gate: %.2f%% line coverage (%d/%d statements), gate is %.2f%%\n",
    $percent,
    $coveredStatements,
    $statements,
    $threshold
);

if ($percent + 1e-9 < $threshold) {
    fwrite(STDERR, sprintf("coverage-gate: FAIL - %.2f%% is below the %.2f%% gate\n", $percent, $threshold));
    exit(1);
}

echo "coverage-gate: PASS\n";
exit(0);
