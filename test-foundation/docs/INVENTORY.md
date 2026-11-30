# Inventory

Status of every item, with the evidence for it. "Verified" means it was **executed** and the result was
read. Nothing is described as validated unless it appears in the Verified section.

## Verified (executed, results read)

| Item | Result | How |
|------|--------|-----|
| Node tests of discovery, governance, suite builder, org guard and gate (fake `sf`) | **39 of 39 passed** | `npm run test:scripts` (Node 22) |
| LWC Jest, `tfMessageBanner` | **7 of 7 passed** | `npm run test:unit` |
| Apex syntax of all 13 classes | **0 syntax errors** | `npm run check:apex` (open-source Apex grammar; syntax only) |
| Code Analyzer on `force-app` | **0 findings of severity 1 or 2.** 142 findings in total: 32 of severity 3, 110 of severity 4 | `sf code-analyzer run` (code-analyzer 0.53.0, engines retire-js, eslint, pmd, cpd, regex) |
| Code Analyzer exit behavior | Exit code 3 with `--severity-threshold 3` (findings at that level exist), 0 with `--severity-threshold 2` | Run twice, exit codes read |
| Analyzer JSON shape expected by the parser | Parser accepted the real 145-violation output | `parseAnalyzer` on the real file |
| `sf` flags used by the gate | `apex run test` (`--suite-names`, `--class-names`, `--test-level`, `--tests`, `--code-coverage`, `--result-format json`, `--output-dir`, `--wait`); `project deploy start` (`--test-level NoTestRun`); `project deploy validate` (`--test-level`, `--tests`, `--source-dir`, `--wait`, `--junit`, `--results-dir`); `code-analyzer run` (`--workspace`, `--config-file`, `--output-file`, `--severity-threshold`) | `--help` of Salesforce CLI 2.159.7 |

The Code Analyzer severity 3 and 4 findings were reviewed. Real findings (an unused variable, an empty block,
an unintended SOQL in a loop) were fixed or marked as intentional. What remains is mostly `ApexDoc`,
`ApexUnitTestClassShouldHaveRunAs`, `AvoidBooleanMethodParameters` and `ExcessiveParameterList` (style), plus
`ApexUnitTestClassShouldHaveAsserts` reported on tests that assert through the `BulkAssert` and `SecurityAssert`
helpers, which that rule does not recognize. None blocks at the default threshold.

## Implemented, not verified (needs a Salesforce org)

| Item | What is unknown until it runs |
|------|-------------------------------|
| All Apex helper classes and their tests | Compilation against the org, and every assertion |
| `TestDataFactory` | Whether the org's validation rules, required fields and duplicate rules accept the default records |
| `TestUserFactory`, `SecurityAssertTest` | License availability. The Salesforce license had no free seat when the Digital Wallet was last read |
| `SecurityAssertTest` | The permissions of the `Profile` object and of `Profile.Name` for a standard user, assumed from platform behavior |
| `AsyncTestSupportTest` | Whether an unhandled queueable exception is rethrown at `Test.stopTest()` or recorded as a failed job. The test accepts either |
| `SecurityAssert` user-mode helpers | The exact exception type thrown for a user-mode violation (the helper catches any exception) |
| Parsers of `sf apex run test` JSON | Written against the documented shape and tested on hand-written fixtures. Not checked against a real run |
| `ProdDeploymentGate` deployment and execution | Never deployed |
| Governance coverage rule | Evaluated only from a real run's coverage, which has not happened |

## Templates (not executable)

`TriggerTest`, `CalloutTest`, `AsyncTest`, `SecurityTest`, `FlowTest.flowtest-meta.xml`, `lwcComponent.test.js`
and `validate-target-org.sh` are starting points. None is a test, none counts as coverage and none has run.
The Flow Test template's element names come from memory of the metadata format; create the real file in Flow
Builder and retrieve it instead of editing the template by hand.

## Unsupported by the platform or by design

| Item | Reason |
|------|--------|
| Arbitrary permissions created from a test | Permission sets must already exist as metadata |
| Permission Set License assignment | Not implemented; needs license-aware setup |
| Running a queueable chain end to end in a test | Platform limit on chained jobs in tests |
| More than one batch chunk in a test | Platform runs one `execute()` chunk in a test |
| CPU time assertions | Not deterministic; deliberately absent |
| Native Flow Tests for every flow type | Support depends on flow type and release; configurable, not assumed |
| Universal coverage of future components | Templates and discovery reduce the work; each new component still needs a real test |

## Blocked

| Item | Blocker, as last observed |
|------|---------------------------|
| Deploying and running anything in the Test Driven sandbox | The sandbox `testdriven` (Developer Pro) showed status **Processing** with Org Id **Pending** in Setup, with no "Log In" action. No Salesforce CLI alias exists for it, and the alias is not inferred from the display name |
| Real coverage and real test results | Depends on the item above |
| Running the gate end to end | Depends on the item above |
| CI run of `test-foundation-tests.yml` | The workflow exists but has not run on GitHub |
