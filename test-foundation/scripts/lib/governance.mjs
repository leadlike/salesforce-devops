import { mapComponentsToTests } from './discovery.mjs';
import { findException, auditExceptions } from './exceptions.mjs';

/**
 * Governance report: policy checks over source (and over coverage when a test run is supplied).
 * Severity "violation" fails the governance bit of the gate; "warning" and "info" are reported only.
 *
 * Policy vs platform: `coverageTarget` (default 85) is this repository's internal policy.
 * Salesforce's own deployment rule (75% of Apex lines overall for production deployments, plus
 * each deployed class/trigger needing coverage) is a different mechanism and is enforced by the
 * platform during validation, not here.
 */
export function buildGovernanceReport({ source, config = {}, exceptions = [], coverage = null, now = new Date() }) {
  const findings = [...auditExceptions(exceptions, now)];
  const suppressed = [];
  const add = (finding, check, attrs) => {
    const exception = findException(exceptions, check, attrs, now);
    if (exception) suppressed.push({ ...finding, exception: { reason: exception.reason, owner: exception.owner, expires: exception.expires } });
    else findings.push(finding);
  };

  // 1. SeeAllData=true
  for (const cls of source.classes.filter((c) => c.isTest && c.seeAllData)) {
    add(
      { id: 'SEE_ALL_DATA', severity: 'violation', component: cls.name, message: 'uses @IsTest(SeeAllData=true); tests must create their own data' },
      'seeAllData',
      { component: cls.name }
    );
  }

  // 2. Several triggers on one object
  const byObject = new Map();
  for (const t of source.triggers) byObject.set(t.object, [...(byObject.get(t.object) ?? []), t.name]);
  for (const [object, names] of byObject) {
    if (names.length > 1) {
      add(
        { id: 'MULTIPLE_TRIGGERS', severity: 'violation', component: object, message: `${names.length} triggers on ${object}: ${names.sort().join(', ')}` },
        'multipleTriggers',
        { component: object }
      );
    }
  }

  // 3. Components without any referencing test (heuristic: a missing reference is a lead, not proof)
  const mapping = mapComponentsToTests(source, config);
  for (const row of [...mapping.classes, ...mapping.triggers]) {
    if (row.basis === 'none') {
      add(
        { id: 'NO_TEST_FOUND', severity: 'warning', component: row.component, message: 'no test class references this component or follows its naming convention' },
        'noTest',
        { component: row.component }
      );
    }
  }

  // 4. Coverage policy (only when a real test run was supplied)
  const target = config.coverageTarget ?? 85;
  const coverageRows = [];
  if (coverage) {
    const production = new Set([...source.classes.filter((c) => !c.isTest).map((c) => c.name), ...source.triggers.map((t) => t.name)]);
    for (const row of coverage.filter((r) => production.has(r.name))) {
      coverageRows.push(row);
      if (row.percent < target) {
        add(
          {
            id: 'COVERAGE_BELOW_TARGET',
            severity: 'violation',
            component: row.name,
            message: `${row.percent}% < internal target ${target}%; uncovered lines: ${row.uncoveredLines.slice(0, 20).join(', ') || 'n/a'}`
          },
          'coverage',
          { component: row.name }
        );
      }
    }
    const reported = new Set(coverage.map((r) => r.name));
    for (const name of production) {
      if (!reported.has(name)) {
        findings.push({ id: 'NO_COVERAGE_DATA', severity: 'warning', component: name, message: 'absent from the coverage data of this run (0 executed lines, or not in the org)' });
      }
    }
  }

  // 5. Flows: active flows, whether a native Flow Test is supported for their type, whether one exists
  const supported = config.flowTestSupportedTriggerTypes ?? ['RecordBeforeSave', 'RecordAfterSave'];
  const flowRows = source.flows
    .filter((f) => f.status === 'Active')
    .map((f) => {
      const tests = source.flowTests.filter((t) => t.flowApiName === f.name).map((t) => t.name);
      const testable = supported.includes(f.triggerType ?? '');
      return { flow: f.name, processType: f.processType, triggerType: f.triggerType, nativeFlowTestSupported: testable, tests };
    });
  for (const row of flowRows) {
    if (row.nativeFlowTestSupported && row.tests.length === 0) {
      add(
        { id: 'FLOW_WITHOUT_TEST', severity: 'violation', component: row.flow, message: `active ${row.triggerType} flow has no Flow Test` },
        'flowTest',
        { component: row.flow }
      );
    } else if (!row.nativeFlowTestSupported) {
      findings.push({
        id: 'FLOW_TEST_NOT_APPLICABLE',
        severity: 'info',
        component: row.flow,
        message: `trigger type "${row.triggerType ?? 'none'}" is not in flowTestSupportedTriggerTypes; cover it with an Apex or integration test`
      });
    }
  }

  // 6. LWC bundles without Jest tests
  for (const bundle of source.lwc.filter((b) => !b.hasJest)) {
    add(
      { id: 'LWC_WITHOUT_JEST', severity: 'warning', component: bundle.name, message: 'LWC bundle has no __tests__ folder' },
      'lwcJest',
      { component: bundle.name }
    );
  }

  const order = { violation: 0, warning: 1, info: 2 };
  findings.sort((a, b) => order[a.severity] - order[b.severity] || a.id.localeCompare(b.id) || String(a.component).localeCompare(String(b.component)));

  return {
    policy: { coverageTarget: target, platformMinimumNote: 'Salesforce requires 75% Apex coverage for production deployments; enforced by the platform, separate from this policy.' },
    summary: {
      violations: findings.filter((f) => f.severity === 'violation').length,
      warnings: findings.filter((f) => f.severity === 'warning').length,
      info: findings.filter((f) => f.severity === 'info').length,
      suppressedByException: suppressed.length,
      coverageEvaluated: Boolean(coverage)
    },
    findings,
    suppressed,
    mapping,
    coverage: coverageRows,
    flows: flowRows
  };
}

export function renderMarkdown(report) {
  const lines = ['# Governance report', ''];
  const s = report.summary;
  lines.push(`Violations: **${s.violations}** | warnings: ${s.warnings} | info: ${s.info} | suppressed by exception: ${s.suppressedByException}`);
  lines.push(`Coverage evaluated: ${s.coverageEvaluated ? 'yes (from a real test run)' : 'no - no test run was supplied, coverage rules were NOT checked'}`);
  lines.push('', `Policy: internal coverage target ${report.policy.coverageTarget}%. ${report.policy.platformMinimumNote}`, '');
  lines.push('| Severity | Check | Component | Detail |', '|---|---|---|---|');
  for (const f of report.findings) lines.push(`| ${f.severity} | ${f.id} | ${f.component} | ${f.message.replace(/\|/g, '\\|')} |`);
  if (report.suppressed.length) {
    lines.push('', '## Suppressed by reviewed exception', '', '| Check | Component | Owner | Expires | Reason |', '|---|---|---|---|---|');
    for (const f of report.suppressed) lines.push(`| ${f.id} | ${f.component} | ${f.exception.owner} | ${f.exception.expires} | ${f.exception.reason} |`);
  }
  lines.push('', '## Component to test mapping (heuristic, not proof of coverage)', '', '| Component | Basis | Tests |', '|---|---|---|');
  for (const r of [...report.mapping.classes, ...report.mapping.triggers]) lines.push(`| ${r.component} | ${r.basis} | ${r.tests.join(', ')} |`);
  return `${lines.join('\n')}\n`;
}
