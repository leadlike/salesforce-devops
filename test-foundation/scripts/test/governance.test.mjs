import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { loadSource } from '../lib/source.mjs';
import { buildGovernanceReport, renderMarkdown } from '../lib/governance.mjs';
import { parseCoverage } from '../lib/results.mjs';

const root = fileURLToPath(new URL('./fixtures/project', import.meta.url));
const source = loadSource(root);
const NOW = new Date('2026-06-01T00:00:00Z');
const ids = (r) => r.findings.map((f) => `${f.id}:${f.component}`);

test('static checks: SeeAllData, multiple triggers, unmapped components, flows, LWC', () => {
  const r = buildGovernanceReport({ source, config: {}, now: NOW });
  assert.ok(ids(r).includes('SEE_ALL_DATA:LegacyAllDataTest'));
  assert.ok(ids(r).includes('MULTIPLE_TRIGGERS:Account'));
  assert.ok(ids(r).includes('NO_TEST_FOUND:Orphan'));
  assert.ok(ids(r).includes('FLOW_WITHOUT_TEST:Active_Before'));
  assert.ok(ids(r).includes('FLOW_TEST_NOT_APPLICABLE:Screen_Flow'));
  assert.ok(ids(r).includes('LWC_WITHOUT_JEST:noJest'));
});

test('draft flows are ignored', () => {
  const r = buildGovernanceReport({ source, config: {}, now: NOW });
  assert.ok(!ids(r).some((x) => x.includes('Draft_Flow')));
});

test('without a test run the report states that coverage was NOT checked', () => {
  const r = buildGovernanceReport({ source, config: {}, now: NOW });
  assert.equal(r.summary.coverageEvaluated, false);
  assert.match(renderMarkdown(r), /coverage rules were NOT checked/);
  assert.ok(!ids(r).some((x) => x.startsWith('COVERAGE_BELOW_TARGET')));
});

test('a valid exception suppresses a finding and stays visible in the report', () => {
  const exceptions = [{ check: 'seeAllData', component: 'LegacyAllDataTest', reason: 'documented platform necessity', owner: 'qa-lead', expires: '2026-12-31' }];
  const r = buildGovernanceReport({ source, config: {}, exceptions, now: NOW });
  assert.ok(!ids(r).includes('SEE_ALL_DATA:LegacyAllDataTest'));
  assert.equal(r.suppressed.length, 1);
  assert.match(renderMarkdown(r), /documented platform necessity/);
});

test('an expired exception stops suppressing and is reported itself', () => {
  const exceptions = [{ check: 'seeAllData', component: 'LegacyAllDataTest', reason: 'old', owner: 'qa-lead', expires: '2026-01-01' }];
  const r = buildGovernanceReport({ source, config: {}, exceptions, now: NOW });
  assert.ok(ids(r).includes('SEE_ALL_DATA:LegacyAllDataTest'));
  assert.ok(ids(r).some((x) => x.startsWith('EXCEPTION_EXPIRED')));
});

test('an exception without owner or reason is itself a violation', () => {
  const r = buildGovernanceReport({ source, config: {}, exceptions: [{ check: 'seeAllData', component: 'X', expires: '2030-01-01' }], now: NOW });
  assert.ok(r.findings.some((f) => f.id === 'EXCEPTION_INVALID' && /owner/.test(f.message)));
});

const run = (rows) => ({ result: { coverage: { coverage: rows } } });

test('coverage below the 85% policy is a violation, with uncovered lines listed', () => {
  const coverage = parseCoverage(run([{ name: 'AccountService', totalLines: 10, totalCovered: 8, lines: { 1: 1, 2: 1, 3: 0, 4: 0, 5: 1 } }]));
  const r = buildGovernanceReport({ source, config: { coverageTarget: 85 }, coverage, now: NOW });
  const f = r.findings.find((x) => x.id === 'COVERAGE_BELOW_TARGET');
  assert.equal(f.component, 'AccountService');
  assert.match(f.message, /80% < internal target 85%.*3, 4/);
});

test('coverage at or above the policy passes and absent components are reported as no data', () => {
  const coverage = parseCoverage(run([{ name: 'AccountService', totalLines: 20, totalCovered: 18, lines: {} }]));
  const r = buildGovernanceReport({ source, config: { coverageTarget: 85 }, coverage, now: NOW });
  assert.ok(!r.findings.some((x) => x.id === 'COVERAGE_BELOW_TARGET'));
  assert.ok(ids(r).includes('NO_COVERAGE_DATA:Orphan'));
  assert.equal(r.summary.coverageEvaluated, true);
});

test('test classes are not subject to the production coverage policy', () => {
  const coverage = parseCoverage(run([{ name: 'AccountServiceTest', totalLines: 10, totalCovered: 1, lines: {} }]));
  const r = buildGovernanceReport({ source, config: {}, coverage, now: NOW });
  assert.ok(!r.findings.some((x) => x.id === 'COVERAGE_BELOW_TARGET'));
});
