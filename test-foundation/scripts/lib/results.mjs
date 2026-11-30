// Parsers for machine-readable output of `sf apex run test --result-format json` and
// `sf code-analyzer run --output-file *.json`. Defensive: unknown shapes yield explicit errors,
// never a silent pass.

export function parseTestRun(json) {
  const result = json?.result ?? json;
  const summary = result?.summary;
  if (!summary || typeof summary.outcome === 'undefined') {
    throw new Error('Unrecognized apex test result: no summary.outcome');
  }
  const failures = (result.tests ?? [])
    .filter((t) => t.Outcome === 'Fail' || t.outcome === 'Fail' || t.Outcome === 'CompileFail')
    .map((t) => ({
      name: t.FullName ?? t.fullName ?? t.ApexClass?.Name ?? 'unknown',
      message: t.Message ?? t.message ?? '',
      stackTrace: t.StackTrace ?? t.stackTrace ?? ''
    }));
  return {
    outcome: summary.outcome,
    testsRan: Number(summary.testsRan ?? 0),
    passing: Number(summary.passing ?? 0),
    failing: Number(summary.failing ?? 0),
    skipped: Number(summary.skipped ?? 0),
    failures,
    passed: summary.outcome === 'Passed' && Number(summary.failing ?? 0) === 0 && Number(summary.testsRan ?? 0) > 0
  };
}

/** @returns {Array<{name:string,totalLines:number,covered:number,percent:number,uncoveredLines:number[]}>} */
export function parseCoverage(json) {
  const result = json?.result ?? json;
  const rows = result?.coverage?.coverage;
  if (!Array.isArray(rows)) return [];
  return rows.map((row) => {
    const lines = row.lines ?? {};
    const uncoveredLines = Object.entries(lines)
      .filter(([, hits]) => Number(hits) === 0)
      .map(([line]) => Number(line))
      .sort((a, b) => a - b);
    const totalLines = Number(row.totalLines ?? Object.keys(lines).length);
    const covered = Number(row.totalCovered ?? totalLines - uncoveredLines.length);
    const percent = totalLines === 0 ? 100 : Math.round((covered / totalLines) * 1000) / 10;
    return { name: row.name, totalLines, covered, percent, uncoveredLines };
  });
}

/** Code Analyzer v5 JSON: violations[] with severity 1 (critical) .. 5. */
export function parseAnalyzer(json) {
  if (!json || !Array.isArray(json.violations)) {
    throw new Error('Unrecognized Code Analyzer output: no violations array');
  }
  return json.violations.map((v) => {
    const location = v.locations?.[v.primaryLocationIndex ?? 0] ?? {};
    return {
      rule: v.rule,
      engine: v.engine,
      severity: Number(v.severity),
      file: location.file ?? '',
      line: location.startLine ?? null,
      message: v.message ?? ''
    };
  });
}
