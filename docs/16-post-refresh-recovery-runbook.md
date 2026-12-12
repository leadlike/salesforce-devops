# Chapter 16. Post-refresh recovery runbook: SAML SSO with Google Workspace

> **Status: `local-tested`, plus one documented real run.** The procedure below was run end to end on one real sandbox refresh (a Developer sandbox, Enterprise Edition org, Google Workspace as SAML identity provider). It ended with a working SSO login. One run is evidence, not proof: other orgs, identity providers and sandbox types may behave differently. The implementation that was used belongs to a private project. This chapter describes the pattern and the lessons, without org-specific values.

## 1. Problem

A sandbox is refreshed on a fixed cycle (here, every two weeks). Each refresh replaces it with a copy of production. Single sign-on (SSO) then fails until several settings are fixed, some in Salesforce and some in the identity provider (IdP). Done by hand, the repair is slow and easy to get wrong. The goal is a procedure that is the same at every refresh, mostly automated, and that cannot touch production by mistake.

## 2. What a refresh breaks (observed)

| Item | State after the refresh | Why SSO fails |
|------|------------------------|---------------|
| Org ID | New | The IdP's ACS URL carries `?so=<Org ID>` and still points to the deleted copy |
| SAML setting (`SamlSsoConfig`) | Copied from production: production entity ID and login URL | Assertions are built for, and validated against, the wrong audience |
| Identity mapping | Copied from production. Here: `Username` | Sandbox usernames get a `.<sandbox>` suffix, so the IdP's NameID (an email) matches no user |
| Federation IDs | Copied from production. Often empty when production maps on `Username` | Switching the sandbox to `FederationId` mapping needs a value on every user |
| My Domain > Authentication Configuration | The IdP button was **not** enabled after the refresh | No "Log in with ..." button. This setting is not deployable with the CLI |
| Request-signing certificate | Copied with its private key and the same record Id | Not broken. The Id can be read from the copied SAML setting |
| IdP signing certificate | Public, unchanged | Not broken. It can be versioned in Git |
| MFA methods of sandbox users | Must be registered again | Extra step at first login |

The certificate question has a simple answer for refreshes: the private key travels with the copy. It only becomes a problem for empty orgs such as scratch orgs (see [SSO in scratch orgs and certificate handling](sso-scratch-orgs-and-certificates.md)).

## 3. Design

Three parts, each with one job.

1. **A `SandboxPostCopy` Apex class, deployed in production.** Salesforce runs it at the end of the refresh when it is named in the refresh dialog. It sets each in-scope user's Federation ID to their IdP email: `<x>@<domain>.<sandbox>` becomes `<x>@<domain>`. It only touches active standard users of one domain. It is tested with `Test.testSandboxPostCopyScript`.
2. **A single post-refresh script run with the Salesforce CLI.** It has a plan mode (reads and `--dry-run` deploys) and an apply mode. In order, it:
   - guards the target: the instance URL must be the expected sandbox's My Domain, the Org ID must not be production's, and `Organization.IsSandbox` must be true;
   - retrieves the copied SAML setting and reports drift (entity ID, login URL, mapping);
   - reuses the request-signing certificate Id from that copied setting;
   - renders the sandbox's SAML setting from a template (sandbox URL, new Org ID, `FederationId` mapping, the public IdP certificate) and deploys it, together with the SSO block of the security settings only;
   - realigns Federation IDs again with anonymous Apex, as a safety net (for example on a refresh started before the class existed);
   - checks that the login page shows the IdP button;
   - prints the exact ACS URL and entity ID for the IdP, and writes a JSON report.
3. **A short manual list.** These are the steps no available API covers.

### Manual steps that remain

1. Tick the IdP in My Domain > Authentication Configuration.
2. In the IdP's admin console, set the sandbox app's ACS URL to the printed value. Then reload the page and check the value, because the console can show the old value until the reload.
3. Test in a new private window, and look for a SAML entry in `LoginHistory`.

A way to remove step 2, **not tested yet**: if Salesforce accepts the assertion on the My Domain URL without `so`, the IdP app's ACS URL no longer depends on the Org ID and never needs to change.

## 4. Failure model and lessons from the run

| Observation | Lesson |
|-------------|--------|
| "Single Sign-On Error" on the Salesforce page, and an **empty** SAML Assertion Validator in the sandbox | The assertion went to another org. Check the IdP's ACS URL (the Org ID after `so=`) before anything else |
| The first plan run failed at the Federation ID step: template placeholders were replaced only at their first occurrence, which was in a comment | Replace every occurrence, keep placeholders out of comments, and make the offline test fail when a placeholder survives |
| The Apex log echoes the source code, which contains the same markers as the debug output | Parse only `USER_DEBUG` lines |
| The browser login of the CLI timed out twice while the operator was away | Start `sf org login web` only when the person is at the screen |
| An AI agent fell back to a hosted Salesforce connector when the CLI was missing; that connector's egress IP is the kind Salesforce auto-freezes users for | State the rule "CLI only, stop otherwise" explicitly, and install the CLI first |

## 5. Tests and evidence

- Offline: the script runs against a fake `sf` executable. The tests check that a production URL and a production Org ID are refused, that the rendered setting uses `FederationId`, and that the Federation ID step compiles and is parsed.
- Apex: two tests for the post-copy class (in-scope user updated, other domain untouched; dry run changes nothing). Both passed on deployment to production, with 100% coverage of the class.
- Real run: one refresh, recovered with the script, then a successful SSO login confirmed by the operator.

What is **not** verified: other IdPs, OIDC, Experience Cloud users with just-in-time provisioning, Full and Partial Copy sandboxes, and the ACS URL without `so`.

## 6. Related pages

- [Chapter 14: SSO audit and Federation ID reconciliation](14-sso-audit-federation-id-reconciliation.md)
- [Post-refresh recovery architecture](sso-post-refresh-recovery-architecture.md) (design that this chapter puts into practice for one case)
- [Chapter 8: Org Guard](08-org-guard.md) (the same "check the org identity before acting" principle)
