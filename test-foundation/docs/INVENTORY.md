# Inventory

Status of every item, with the evidence for it. "Verified" means it was **executed** and the result was
read. Nothing is described as validated unless it appears in the Verified section.

## Verified (executed, results read)

### In a Salesforce sandbox (one org, one run)

Target: a Developer Pro sandbox of an Enterprise Edition org, run from its Agentforce Vibes IDE terminal
(Salesforce CLI 2.158.7, Code Analyzer 5.16.0, Node 22.22, Java 21). Org Id confirmed against the expected value
before any deployment. Branch commit `cf7b1c0`.

| Item | Result |
|------|--------|
| Deployment of `force-app` (`--test-level NoTestRun`) | **Succeeded** |
| Apex tests through the `ProdDeploymentGate` suite (7 classes) | **50 of 50 passed** |
| Code Analyzer | 163 findings, **0 of severity 1 or 2** (nothing blocking) |
| Governance report, with coverage from the run | 0 violations, 0 warnings. Little production code exists here, so coverage says little |
| LWC Jest | **Passed** (exit code 0) |
| Gate exit code | **0** |

What the first runs found, and what changed because of it (real defects that offline checks could not see):

| Finding | Cause | Fix |
|---------|-------|-----|
| 5 compile errors | A parameter named `pattern` hid `System.Pattern`; `@IsTest` on an exception class; a `Batchable` as an inner class; a SOQL filter on `Account.Description` | Corrected |
| 9 of 46 first-run test failures | Negative tests caught `AssertException`, which Apex cannot catch | Helpers now throw `TestCheckException` |
| 12 of 46 first-run test failures | The org makes a custom field required on Account (text/picklist type) and a custom lookup required on Opportunity | `TestDataFactory` fills required fields and creates required parents |
| Jest suite failing in the gate | Jest collected a sample file under `scripts/test/fixtures` | `scripts/` is ignored by Jest |

Assumptions confirmed by that run: a standard user cannot create `Profile` records, user creation consumed a license
without error (4 were free), and no Mixed DML error occurs after user creation.

### Offline (no org)

| Item | Result | How |
|------|--------|-----|
| Node tests of discovery, governance, suite builder, org guard and gate (fake `sf`) | **39 of 39 passed** | `npm run test:scripts` (Node 22) |
| Apex syntax of all 17 classes | **0 syntax errors** | `npm run check:apex` (syntax only) |
| `sf` flags used by the gate | Present in Salesforce CLI 2.159.7 | `--help` output |

Code Analyzer findings of severity 3 and 4 were reviewed; what remains is mostly `ApexDoc`,
`ApexUnitTestClassShouldHaveRunAs`, `AvoidBooleanMethodParameters` and `ExcessiveParameterList` (style), plus
`ApexUnitTestClassShouldHaveAsserts` on tests that assert through helper classes the rule does not recognize.

## Implemented, not verified

| Item | What is unknown |
|------|-----------------|
| Any org other than the one above | The same tests may fail on an org with other required fields, validation rules, duplicate rules or record types. Supply those through `overrides` |
| Required lookups that cannot be created | A parent with its own validation rule, a polymorphic lookup, or a lookup to the same object is left unset, and the insert error names it |
| `SecurityAssert` user-mode helpers | The exact exception type for a user-mode violation (the helper catches any exception) |
| Queueable failure behavior | Whether the platform rethrows at `Test.stopTest()` or records a failed job. The test accepts either |
| `RunSpecifiedTests` path of the gate | Not run against an org (only `--mode suite` and `--mode local` were) |
| `--mode local` / `sf project deploy validate --test-level RunLocalTests` in one sandbox (2026-11-30) | Executed: 88 local tests ran, 77 passed, 11 failed, exit 1 (as designed). All 11 failures are pre-existing org tests (a welcome-mail flow hitting `NO_MASS_MAIL_PERMISSION`, and two assertion failures in an existing test class), none from this foundation. Org-wide coverage was 55% < 75%, so the validation reported `FailedValidationError`. The gate correctly blocks; the org's own tests/coverage need fixing before a prod deploy. |
| `sf project deploy validate` against another org | Never run; the template is not executed |
| CI workflow `test-foundation-tests.yml` | Runs the offline checks only (Node tests, Apex syntax parse, Jest) on one runner. Last run on this branch: success. It never touches an org |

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

Nothing is blocked at the moment. Validation of a deployment into another org was not requested and not run.
