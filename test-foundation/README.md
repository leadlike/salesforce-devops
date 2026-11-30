# Test foundation

A reusable Salesforce testing foundation: test helpers, non-deployable templates, governance checks
and a repeatable deployment gate driven by the `sf` CLI.

> **Status: executed once in one Salesforce sandbox.** In that run (Developer Pro sandbox, Enterprise Edition) the
> gate deployed `force-app`, ran 50 Apex tests (50 passed) and LWC Jest (passed), and exited 0. It is one org on
> one date, not proof for other orgs. See [docs/INVENTORY.md](docs/INVENTORY.md) for exactly what was and was not verified.

Everything here is fictional and generic: no real org Ids, tenant URLs, users or secrets belong in this
folder. The expected Org Id of the target sandbox goes in `config/gate.local.json`, which is git-ignored.

## What is in the box

| Path | What it is | Deployed? |
|------|------------|-----------|
| `force-app/main/default/classes/` | Helpers (`TestDataFactory`, `TestUserFactory`, `HttpMockRouter`, `BulkAssert`, `AsyncTestSupport`, `SecurityAssert`) and one test class each | Yes, to a sandbox |
| `force-app/main/default/lwc/tfMessageBanner/` | One isolated LWC with Jest tests, proving the Jest setup | Yes, to a sandbox |
| `force-app/main/default/testSuites/` | `ProdDeploymentGate`, **generated** by `npm run suite` | Yes, to a sandbox |
| `templates/` | Trigger, callout, async, security, Flow Test and LWC templates, plus a target-org validation script | **No** (outside `force-app`, `.template` suffix) |
| `scripts/` | Discovery, suite builder, governance report, gate runner, with offline tests | No |
| `config/` | Gate policy, reviewed exceptions, Code Analyzer config | No |

The helpers are `@IsTest` classes. Salesforce does not report coverage for `@IsTest` classes, so their
quality is shown by their tests passing, not by a coverage percentage.

## Requirements

Node.js 22 or later, the Salesforce CLI (`sf`) with the Code Analyzer plugin, and Java (used by the
Code Analyzer's PMD engine). For the gate itself: an authenticated alias for the **sandbox** you target.

```sh
npm install
```

## Offline checks (no org)

```sh
npm run test:scripts   # tests of the discovery, governance and gate scripts, against a fake sf
npm run check:apex     # syntax parse of every Apex class (does not compile)
npm run test:unit      # LWC Jest
```

## Running the gate against a sandbox

```sh
cp config/gate.local.example.json config/gate.local.json   # put the real Org Id of the sandbox in it
node scripts/run-gate.mjs --target-org <alias> --deploy-source
```

The gate:

1. **Refuses unless the target is confirmed.** It resolves the alias with `sf org display`, compares the
   Org Id with the expected one (never inferred from the alias), and checks `Organization.IsSandbox`.
   Production is refused. Any ambiguity stops the run.
2. **Discovers tests from source** (class-level `@IsTest` with at least one test method) and reports
   discovered, included and excluded classes with the reason for each exclusion.
3. **Rebuilds `ProdDeploymentGate.testSuite-meta.xml`** from the included tests, sorted and stable so Git
   diffs show only real changes.
4. With `--deploy-source`, deploys `force-app` to the sandbox with `--test-level NoTestRun`.
5. **Runs Code Analyzer** and blocks on severity 1 or 2 unless a reviewed exception covers the finding.
6. **Runs the Apex tests** with `sf apex run test` (`--mode suite|local|specified`, default `suite`),
   waits, writes JSON results and coverage to `test-results/`.
7. **Builds the governance report** from source and from that run's coverage.
8. **Runs LWC Jest** when LWC bundles and the `test:unit` script exist; otherwise reports it as skipped.

### Exit code

The exit code is a bit mask, so a pipeline can tell which layer failed. Governance is deliberately a
separate bit from platform validation.

| Bit | Meaning |
|-----|---------|
| 1 | Apex tests failed, did not run, or the result was unreadable |
| 2 | Code Analyzer severity 1/2 finding without a reviewed exception |
| 4 | Governance violation (policy), reported separately from the platform result |
| 8 | LWC Jest failed |
| 64 | Tooling or configuration problem (no tests discovered, no readable analyzer output). Fails closed |
| 128 | Target org identity not confirmed, or not a sandbox |

## Suites, `RunLocalTests` and `RunSpecifiedTests`

A named suite is an organizational aid. In this gate it is used by `sf apex run test --suite-names`, and
`npm run suite` rebuilds it so a new test class is picked up without anyone editing a list.

- `sf apex run test` accepts `--suite-names`, `--class-names`, `--tests` and `--test-level`.
- `sf project deploy validate` and `deploy start` take `--test-level` and `--tests`, **not** a suite name.
  For deployment validation use a test level, not a suite.
- **`RunLocalTests` already includes future local tests**: it runs every local (non-managed) test in the
  target org, including ones added later, with no suite to rebuild. It is the right default for validating
  a deployment.
- **`RunSpecifiedTests`** fits a narrow change when you accept to name the tests. In production, each
  deployed Apex class and trigger must still reach at least 75% coverage from the specified tests, so a
  missing test fails the validation.

## Validating another org

Passing the gate in the Test Driven sandbox does **not** validate a deployment into another org. Use
[`templates/validate-target-org.sh.template`](templates/validate-target-org.sh.template) as a starting
point. It is a template that nothing in this repository executes.

## Adding tests for something new

1. Copy the matching file from `templates/`, rename it, replace each `<<PLACEHOLDER>>`, remove `.template`.
2. Put it next to the component, with a class-level `@IsTest` and at least one assertion on a **business
   outcome**. A test that only proves "no exception" is not accepted as evidence.
3. Run `npm run suite`. Discovery adds it to `ProdDeploymentGate`; nothing else to edit.
4. Run the gate. The governance report lists components with no referencing test as warnings.

## Governance checks

`npm run governance [-- --coverage test-results/apex-test-result.json]` writes
`test-results/governance-report.{json,md}` and exits with 4 on violations.

| Check | Severity | Notes |
|-------|----------|-------|
| `SEE_ALL_DATA` | violation | `@IsTest(SeeAllData=true)`; allowed only through a reviewed exception |
| `MULTIPLE_TRIGGERS` | violation | Several triggers on one object; documented exception allowed |
| `NO_TEST_FOUND` | warning | Heuristic: no test mentions the component or follows its name. A lead, not proof |
| `COVERAGE_BELOW_TARGET` | violation | Internal target (default 85%) per custom class/trigger, **only when a real run's coverage is supplied** |
| `FLOW_WITHOUT_TEST` | violation | Active flow whose trigger type is in `flowTestSupportedTriggerTypes` and has no Flow Test |
| `FLOW_TEST_NOT_APPLICABLE` | info | Other active flows: cover them with Apex or integration tests |
| `LWC_WITHOUT_JEST` | warning | Bundle without `__tests__` |
| `EXCEPTION_EXPIRED` / `EXCEPTION_INVALID` | violation | An exception needs `check`, `reason`, `owner`, `expires` |

The 85% figure is this repository's **internal policy**. Salesforce's own deployment rule (75% of Apex
lines overall in production, with each deployed class and trigger needing coverage) is enforced by the
platform during validation and is a different mechanism.

**Flow Tests.** The list of flow trigger types that support native Flow Tests is configuration
(`flowTestSupportedTriggerTypes`), not a claim. Check the current Salesforce Help for what Flow Tests
support in your release before tightening it.

## Exceptions

`config/exceptions.json` holds reviewed exceptions. Each needs an owner, a reason and an expiry date.
An expired exception stops suppressing the finding and is itself reported, so exceptions cannot quietly
become permanent. Code Analyzer findings are excepted with `check: "codeAnalyzer"` plus `rule` and `file`.

## Limitations

- Test users consume real user licenses. If a profile's licenses are all assigned, `TestUserFactory`
  fails with a message saying so.
- Tests cannot invent permissions: a permission set must already exist in the org.
- Permission Set Licenses are not assigned.
- A queueable chain cannot be run end to end in a test; test each link. A batch test runs one chunk.
- CPU time is never asserted: it is not deterministic.
- `System.runAs` changes the user, not the enforcement mode. See `SecurityAssert` and the security template.
- Static mapping of components to tests is heuristic. Only executed coverage is evidence.
- Nothing here validates SSO, data, integrations against real endpoints, or another org.
