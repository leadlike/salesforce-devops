import { existsSync, readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { runSf, parseJson } from './sf.mjs';
import { loadSource } from './source.mjs';
import { discoverTests } from './discovery.mjs';
import { renderSuiteXml } from './suite.mjs';
import { buildGovernanceReport, renderMarkdown } from './governance.mjs';
import { parseTestRun, parseCoverage, parseAnalyzer } from './results.mjs';
import { findException } from './exceptions.mjs';
import { verifyTargetOrg } from './org-guard.mjs';

/** Exit code is a bit mask so a pipeline can tell WHICH layer failed. */
export const EXIT = Object.freeze({
  OK: 0,
  TESTS_FAILED: 1, // platform: Apex tests failed, did not run, or result unreadable
  ANALYZER_BLOCKED: 2, // Code Analyzer severity 1/2 not covered by a reviewed exception
  GOVERNANCE: 4, // governance policy violations (separate from platform validation)
  JEST_FAILED: 8,
  CONFIG_ERROR: 64, // tooling/config problem: fail closed
  ORG_REFUSED: 128 // target org identity not confirmed
});

export function testRunArgs({ mode, alias, config, classNames, outDir }) {
  const base = ['apex', 'run', 'test', '--target-org', alias, '--wait', String(config.testWaitMinutes ?? 30), '--result-format', 'json', '--code-coverage', '--output-dir', outDir];
  if (mode === 'suite') return [...base, '--suite-names', config.suiteName];
  if (mode === 'local') return [...base, '--test-level', 'RunLocalTests'];
  if (mode === 'specified') return [...base, ...classNames.flatMap((n) => ['--class-names', n])];
  throw new Error(`Unknown mode "${mode}" (suite | local | specified)`);
}

function loadJson(file, fallback) {
  return existsSync(file) ? JSON.parse(readFileSync(file, 'utf8')) : fallback;
}

/**
 * Runs the full gate against a sandbox. Every layer reports separately; the exit code is the OR of
 * the failed layers. Nothing here targets production: the org guard refuses non-sandboxes.
 */
export async function runGate({ root, alias, expectedOrgId, mode = 'suite', deploySource = false, skipAnalyzer = false, skipJest = false, runner, log = console.log, now = new Date() }) {
  const config = loadJson(join(root, 'config/gate.config.json'), {});
  const local = loadJson(join(root, 'config/gate.local.json'), {});
  const exceptions = loadJson(join(root, 'config/exceptions.json'), { exceptions: [] }).exceptions ?? [];
  const outDir = join(root, 'test-results');
  mkdirSync(outDir, { recursive: true });
  const summary = { target: alias, mode, steps: {}, exitCode: 0 };
  let exit = 0;

  // 0. Org identity (fail closed)
  const identity = await verifyTargetOrg({ alias, expectedOrgId: expectedOrgId ?? local.expectedOrgId, runner });
  summary.steps.orgGuard = identity;
  if (!identity.ok) {
    log(`REFUSED: ${identity.reasons.join('; ')}`);
    summary.exitCode = EXIT.ORG_REFUSED;
    return finish(summary, outDir);
  }

  // 1. Discovery + suite
  const source = loadSource(root);
  const discovery = discoverTests(source, config);
  summary.steps.discovery = { discovered: discovery.discovered.length, included: discovery.included, excluded: discovery.excluded, suspicious: discovery.suspicious };
  log(`Discovered ${discovery.discovered.length} test classes, included ${discovery.included.length}, excluded ${discovery.excluded.length}`);
  if (discovery.included.length === 0) {
    log('No test classes discovered: refusing to pass an empty gate.');
    summary.exitCode = EXIT.CONFIG_ERROR;
    return finish(summary, outDir);
  }
  const suiteFile = join(root, config.suiteFile);
  const suiteXml = renderSuiteXml(discovery.included);
  mkdirSync(dirname(suiteFile), { recursive: true });
  if (!existsSync(suiteFile) || readFileSync(suiteFile, 'utf8') !== suiteXml) writeFileSync(suiteFile, suiteXml);

  // 2. Optional source deployment (sandbox only, no tests at this stage: the gate runs them next)
  if (deploySource) {
    const deployed = await runSf(['project', 'deploy', 'start', '--source-dir', 'force-app', '--target-org', alias, '--test-level', 'NoTestRun', '--wait', '30', '--json'], { runner, cwd: root });
    summary.steps.deploy = { code: deployed.code };
    if (deployed.code !== 0) {
      log('Deployment to the sandbox failed; tests were not run.');
      summary.exitCode = EXIT.TESTS_FAILED;
      return finish(summary, outDir);
    }
  }

  // 3. Code Analyzer
  if (skipAnalyzer) summary.steps.analyzer = { skipped: true };
  else {
    const file = join(outDir, 'code-analyzer.json');
    const threshold = String(config.codeAnalyzerSeverityThreshold ?? 2);
    const args = ['code-analyzer', 'run', '--workspace', 'force-app', '--severity-threshold', threshold, '--output-file', file];
    if (existsSync(join(root, 'config/code-analyzer.yml'))) args.push('--config-file', 'config/code-analyzer.yml');
    const analyzed = await runSf(args, { runner, cwd: root });
    let violations = null;
    if (existsSync(file)) {
      try {
        violations = parseAnalyzer(JSON.parse(readFileSync(file, 'utf8')));
      } catch (error) {
        summary.steps.analyzer = { error: error.message };
      }
    }
    if (violations === null) {
      summary.steps.analyzer = { ...(summary.steps.analyzer ?? {}), code: analyzed.code, error: 'no readable Code Analyzer output (plugin missing or run failed)' };
      exit |= EXIT.CONFIG_ERROR;
    } else {
      const blocking = violations.filter((v) => v.severity <= Number(threshold));
      const unexcused = blocking.filter((v) => !findException(exceptions, 'codeAnalyzer', { rule: v.rule, file: v.file }, now));
      summary.steps.analyzer = { total: violations.length, blocking: blocking.length, blockingWithoutException: unexcused.length };
      if (unexcused.length) exit |= EXIT.ANALYZER_BLOCKED;
      else if (analyzed.code !== 0 && blocking.length === 0) exit |= EXIT.CONFIG_ERROR;
    }
  }

  // 4. Apex tests (platform validation)
  const args = testRunArgs({ mode, alias, config, classNames: discovery.included, outDir });
  const ran = await runSf(args, { runner, cwd: root });
  const resultFile = join(outDir, 'apex-test-result.json');
  writeFileSync(resultFile, ran.stdout);
  let coverage = null;
  try {
    const parsed = parseTestRun(parseJson(ran.stdout));
    summary.steps.tests = { outcome: parsed.outcome, testsRan: parsed.testsRan, passing: parsed.passing, failing: parsed.failing, failures: parsed.failures, passed: parsed.passed };
    if (!parsed.passed) exit |= EXIT.TESTS_FAILED;
    coverage = parseCoverage(parseJson(ran.stdout));
  } catch (error) {
    summary.steps.tests = { error: error.message, code: ran.code };
    exit |= EXIT.TESTS_FAILED;
  }

  // 5. Governance (separate from platform validation)
  const report = buildGovernanceReport({ source, config, exceptions, coverage, now });
  writeFileSync(join(outDir, 'governance-report.json'), JSON.stringify(report, null, 2));
  writeFileSync(join(outDir, 'governance-report.md'), renderMarkdown(report));
  summary.steps.governance = report.summary;
  if (report.summary.violations > 0) exit |= EXIT.GOVERNANCE;

  // 6. LWC Jest
  const hasLwc = source.lwc.length > 0;
  const pkg = loadJson(join(root, 'package.json'), {});
  if (skipJest) summary.steps.jest = { skipped: true };
  else if (!hasLwc) summary.steps.jest = { skipped: true, reason: 'no LWC bundle in the project' };
  else if (!pkg.scripts?.['test:unit'] || !existsSync(join(root, 'node_modules'))) summary.steps.jest = { skipped: true, reason: 'LWC present but test:unit script or node_modules missing; run npm install' };
  else {
    const jest = await (runner ? runner('npm', ['run', 'test:unit'], { cwd: root }) : runNpm(root));
    summary.steps.jest = { code: jest.code };
    if (jest.code !== 0) exit |= EXIT.JEST_FAILED;
  }

  summary.exitCode = exit;
  return finish(summary, outDir);
}

async function runNpm(cwd) {
  const { spawn } = await import('node:child_process');
  return new Promise((resolve) => {
    const child = spawn('npm', ['run', 'test:unit'], { cwd, shell: false, stdio: 'inherit' });
    child.on('error', () => resolve({ code: 127 }));
    child.on('close', (code) => resolve({ code: code ?? 1 }));
  });
}

function finish(summary, outDir) {
  writeFileSync(join(outDir, 'gate-summary.json'), JSON.stringify(summary, null, 2));
  return summary;
}
