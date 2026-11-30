import { test } from 'node:test';
import assert from 'node:assert/strict';
import { cpSync, mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { runGate, EXIT, testRunArgs } from '../lib/gate.mjs';
import { verifyTargetOrg } from '../lib/org-guard.mjs';
import { parseTestRun, parseAnalyzer } from '../lib/results.mjs';

const fixture = fileURLToPath(new URL('./fixtures/project', import.meta.url));
const ORG = '00D000000000001AAA';
const CONFIG = { suiteName: 'ProdDeploymentGate', suiteFile: 'force-app/main/default/testSuites/ProdDeploymentGate.testSuite-meta.xml', coverageTarget: 85, testWaitMinutes: 5, codeAnalyzerSeverityThreshold: 2 };

function project(extra = {}, exceptions = []) {
  const dir = mkdtempSync(join(tmpdir(), 'gate-'));
  cpSync(fixture, dir, { recursive: true });
  mkdirSync(join(dir, 'config'), { recursive: true });
  writeFileSync(join(dir, 'config/gate.config.json'), JSON.stringify({ ...CONFIG, ...extra }));
  writeFileSync(join(dir, 'config/exceptions.json'), JSON.stringify({ exceptions }));
  return dir;
}

const ok = (result) => ({ code: 0, stdout: JSON.stringify({ result }), stderr: '' });

/** Fake sf: every command is scripted, nothing touches a real org or CLI. */
function fakeSf({ orgId = ORG, isSandbox = true, analyzer = { violations: [] }, analyzerCode = 0, tests, calls = [] } = {}) {
  const runner = async (command, args, { cwd } = {}) => {
    calls.push([command, ...args].join(' '));
    const key = args.slice(0, 2).join(' ');
    if (key === 'org display') return ok({ id: orgId, username: 'u@example.com', instanceUrl: 'https://example.my.salesforce.com' });
    if (key === 'data query') return ok({ records: [{ Id: orgId, IsSandbox: isSandbox, Name: 'Sandbox' }] });
    if (key === 'code-analyzer run') {
      if (analyzer) writeFileSync(args[args.indexOf('--output-file') + 1], JSON.stringify(analyzer));
      return { code: analyzerCode, stdout: '', stderr: '' };
    }
    if (key === 'apex run') return { code: tests ? 0 : 1, stdout: tests ? JSON.stringify({ result: tests }) : 'not json', stderr: '' };
    if (command === 'npm') return { code: 0, stdout: '', stderr: '' };
    return { code: 0, stdout: '{}', stderr: '' };
  };
  runner.calls = calls;
  return runner;
}

const passingRun = (coverage = []) => ({ summary: { outcome: 'Passed', testsRan: 4, passing: 4, failing: 0 }, tests: [], coverage: { coverage } });
const goodCoverage = [{ name: 'AccountService', totalLines: 20, totalCovered: 20, lines: {} }];

test('org guard refuses a mismatching Org Id and never runs tests', async () => {
  const runner = fakeSf({ orgId: '00D999999999999AAA', tests: passingRun() });
  const r = await runGate({ root: project(), alias: 'td', expectedOrgId: ORG, runner, skipJest: true, log: () => {} });
  assert.equal(r.exitCode, EXIT.ORG_REFUSED);
  assert.ok(!runner.calls.some((c) => c.startsWith('sf apex') || c.includes('apex run test')));
});

test('org guard refuses production and refuses to infer the Org Id from the alias', async () => {
  const prod = await verifyTargetOrg({ alias: 'td', expectedOrgId: ORG, runner: fakeSf({ isSandbox: false }) });
  assert.equal(prod.ok, false);
  assert.match(prod.reasons.join(), /NOT a sandbox/);
  const none = await verifyTargetOrg({ alias: 'td', runner: fakeSf() });
  assert.equal(none.ok, false);
  assert.match(none.reasons.join(), /refusing to infer/);
});

test('org guard accepts a matching sandbox (15-char prefix comparison)', async () => {
  const r = await verifyTargetOrg({ alias: 'td', expectedOrgId: ORG.slice(0, 15), runner: fakeSf() });
  assert.equal(r.ok, true);
});

test('everything green except governance: exit code carries ONLY the governance bit', async () => {
  const runner = fakeSf({ tests: passingRun(goodCoverage) });
  const r = await runGate({ root: project(), alias: 'td', expectedOrgId: ORG, runner, skipJest: true, log: () => {} });
  assert.equal(r.steps.tests.passed, true);
  assert.equal(r.steps.analyzer.blocking, 0);
  assert.equal(r.exitCode, EXIT.GOVERNANCE, JSON.stringify(r.steps.governance));
});

test('failing Apex tests set the platform bit and list the failure', async () => {
  const tests = { summary: { outcome: 'Failed', testsRan: 2, passing: 1, failing: 1 }, tests: [{ Outcome: 'Fail', FullName: 'AccountServiceTest.labelWorks', Message: 'boom', StackTrace: 'Class.X' }], coverage: { coverage: [] } };
  const r = await runGate({ root: project(), alias: 'td', expectedOrgId: ORG, runner: fakeSf({ tests }), skipJest: true, log: () => {} });
  assert.ok(r.exitCode & EXIT.TESTS_FAILED);
  assert.equal(r.steps.tests.failures[0].name, 'AccountServiceTest.labelWorks');
});

test('an unreadable test result fails closed instead of passing', async () => {
  const r = await runGate({ root: project(), alias: 'td', expectedOrgId: ORG, runner: fakeSf({ tests: null }), skipJest: true, log: () => {} });
  assert.ok(r.exitCode & EXIT.TESTS_FAILED);
  assert.ok(r.steps.tests.error);
});

test('zero tests executed is not a pass', () => {
  assert.equal(parseTestRun({ summary: { outcome: 'Passed', testsRan: 0, passing: 0, failing: 0 } }).passed, false);
});

const violation = { rule: 'ApexSOQLInjection', engine: 'pmd', severity: 1, primaryLocationIndex: 0, locations: [{ file: 'force-app/main/default/classes/AccountService.cls', startLine: 3 }], message: 'injection' };

test('Code Analyzer severity 1 blocks; a reviewed exception releases it', async () => {
  const blocked = await runGate({ root: project(), alias: 'td', expectedOrgId: ORG, runner: fakeSf({ analyzer: { violations: [violation] }, analyzerCode: 1, tests: passingRun(goodCoverage) }), skipJest: true, log: () => {} });
  assert.ok(blocked.exitCode & EXIT.ANALYZER_BLOCKED);

  const exception = { check: 'codeAnalyzer', rule: 'ApexSOQLInjection', file: 'AccountService.cls', reason: 'static query reviewed', owner: 'sec', expires: '2999-01-01' };
  const released = await runGate({ root: project({}, [exception]), alias: 'td', expectedOrgId: ORG, runner: fakeSf({ analyzer: { violations: [violation] }, analyzerCode: 1, tests: passingRun(goodCoverage) }), skipJest: true, log: () => {} });
  assert.equal(released.exitCode & EXIT.ANALYZER_BLOCKED, 0);
  assert.equal(released.steps.analyzer.blocking, 1);
  assert.equal(released.steps.analyzer.blockingWithoutException, 0);
});

test('severity 3 findings do not block', async () => {
  const minor = { ...violation, severity: 3 };
  const r = await runGate({ root: project(), alias: 'td', expectedOrgId: ORG, runner: fakeSf({ analyzer: { violations: [minor] }, tests: passingRun(goodCoverage) }), skipJest: true, log: () => {} });
  assert.equal(r.exitCode & EXIT.ANALYZER_BLOCKED, 0);
});

test('missing Code Analyzer output is a configuration error, never a silent pass', async () => {
  const r = await runGate({ root: project(), alias: 'td', expectedOrgId: ORG, runner: fakeSf({ analyzer: null, analyzerCode: 127, tests: passingRun(goodCoverage) }), skipJest: true, log: () => {} });
  assert.ok(r.exitCode & EXIT.CONFIG_ERROR);
});

test('the suite file is rebuilt from discovery on every run', async () => {
  const dir = project();
  await runGate({ root: dir, alias: 'td', expectedOrgId: ORG, runner: fakeSf({ tests: passingRun(goodCoverage) }), skipJest: true, log: () => {} });
  const xml = readFileSync(join(dir, CONFIG.suiteFile), 'utf8');
  assert.match(xml, /AccountServiceTest/);
  assert.match(xml, /LegacyAllDataTest/);
  assert.doesNotMatch(xml, /TestUtil/);
});

test('no discovered test class means the gate refuses to pass', async () => {
  const dir = project();
  const empty = mkdtempSync(join(tmpdir(), 'empty-'));
  mkdirSync(join(empty, 'force-app/main/default/classes'), { recursive: true });
  writeFileSync(join(empty, 'sfdx-project.json'), JSON.stringify({ packageDirectories: [{ path: 'force-app' }] }));
  mkdirSync(join(empty, 'config'));
  writeFileSync(join(empty, 'config/gate.config.json'), JSON.stringify(CONFIG));
  const r = await runGate({ root: empty, alias: 'td', expectedOrgId: ORG, runner: fakeSf({ tests: passingRun() }), skipJest: true, log: () => {} });
  assert.equal(r.exitCode, EXIT.CONFIG_ERROR);
  assert.ok(dir);
});

test('test execution arguments per mode (verified flags: suite, level, class names)', () => {
  const base = { alias: 'td', config: CONFIG, outDir: 'out', classNames: ['A', 'B'] };
  assert.deepEqual(testRunArgs({ ...base, mode: 'suite' }).slice(-2), ['--suite-names', 'ProdDeploymentGate']);
  assert.deepEqual(testRunArgs({ ...base, mode: 'local' }).slice(-2), ['--test-level', 'RunLocalTests']);
  assert.deepEqual(testRunArgs({ ...base, mode: 'specified' }).slice(-4), ['--class-names', 'A', '--class-names', 'B']);
  assert.throws(() => testRunArgs({ ...base, mode: 'nope' }));
});

test('deploy-source runs only after the org guard and stops the gate on failure', async () => {
  const calls = [];
  const runner = fakeSf({ tests: passingRun(), calls });
  const failing = async (c, a, o) => (a[0] === 'project' ? { code: 1, stdout: '', stderr: '' } : runner(c, a, o));
  const r = await runGate({ root: project(), alias: 'td', expectedOrgId: ORG, runner: failing, deploySource: true, skipJest: true, log: () => {} });
  assert.ok(r.exitCode & EXIT.TESTS_FAILED);
  assert.ok(!calls.some((c) => c.includes('apex run test')));
});

test('parseAnalyzer rejects an unknown shape instead of returning zero violations', () => {
  assert.throws(() => parseAnalyzer({ nope: true }), /Unrecognized/);
  assert.equal(parseAnalyzer({ violations: [violation] })[0].line, 3);
});

test('the gate writes machine-readable artifacts', async () => {
  const dir = project();
  await runGate({ root: dir, alias: 'td', expectedOrgId: ORG, runner: fakeSf({ tests: passingRun(goodCoverage) }), skipJest: true, log: () => {} });
  for (const f of ['gate-summary.json', 'governance-report.json', 'governance-report.md', 'apex-test-result.json']) {
    assert.ok(existsSync(join(dir, 'test-results', f)), f);
  }
});
