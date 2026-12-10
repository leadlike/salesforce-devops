# SSO in scratch orgs, and certificate handling (design, not implemented)

> **Status: `concept`.** This page is a design and a set of decisions. No code in this repository creates scratch orgs, deploys SSO settings or manages certificates. Statements marked **unverified** have not been tested against a live org.

## 1. Problem

Teams that rely on single sign-on (SSO) ask two questions:

1. Can SSO be part of a scratch org, so that every new environment is reproducible?
2. How are certificates handled when environments are created, refreshed or replaced?

The short answers: scratch orgs can carry the *shape* of an SSO configuration, but a real identity provider (IdP) cannot be pointed at a throwaway org; and certificates have a private-key problem that no pipeline can remove.

## 2. Facts that drive the design

| Fact | Consequence |
|------|-------------|
| A SAML configuration is metadata (`SamlSsoConfig`). It holds the IdP login URL, issuer, identity type and the name of a certificate used to decrypt assertions. | The configuration can be versioned as code. |
| The values the IdP must know (entity ID, ACS URL, logout URL) come from the org's My Domain. When the My Domain URL changes, SAML SSO stops working until the IdP is updated. | Every new org, including every scratch org, has values the IdP has never seen. |
| A scratch org gets a new org ID and a new domain each time it is created. | An SSO configuration is never portable between scratch orgs. |
| Scratch org settings follow the Metadata API: if a setting is supported there, it is supported in a scratch org. `SamlSsoConfig` is a metadata type, not a setting. | Whether it deploys into a scratch org **must be tested**; it is not assumed here. **Unverified.** |
| The `Certificate` metadata type exists. The private key cannot be imported or exported through the API. | Org-generated certificates cannot be copied between orgs. Each org needs its own. |
| Self-signed certificates expire after one year (2048-bit) or two years (4096-bit). | Expiry is a scheduled failure, not an incident. |

## 3. Decisions

**D1. No real SSO in scratch orgs.** A real IdP application would need a new ACS URL and entity ID for every scratch org, and most enterprise IdPs do not accept wildcards. Scratch orgs authenticate with the CLI. Where SSO behaviour must be exercised, use a disposable test IdP, created and destroyed with the scratch org.

**D2. Real SSO is verified in persistent environments only** (sandbox, QA, UAT, production), where the domain is stable between refreshes.

**D3. Keep an administrator who does not depend on SSO** in every environment, so that a broken configuration never locks everyone out. This account is excluded from SSO enforcement by design and is audited.

**D4. One explicit binding per SSO configuration.** Recovery after a refresh needs a record that ties an SSO configuration to the org it belongs to. A configuration without a binding is not restored.

| Field | Purpose |
|-------|---------|
| `configKey` | Stable name of the SSO configuration, independent of any org |
| `orgId` | The org the binding is valid for (15-character canonical form) |
| `environmentType` | `sandbox` or `production`, checked against `IsSandbox` |
| `entityId`, `acsUrl`, `logoutUrl` | Values the IdP must hold for this org, as read from the org |
| `idpCertificateFingerprint` | Fingerprint of the IdP certificate the org must trust |
| `expiresOn` | Earliest expiry among the certificates involved |
| `verifiedAt` | When the binding was last compared with the live org |

After a refresh, the org ID and endpoint values are re-read. If they differ from the binding, the run stops and a person updates the binding through review. The tool never rewrites a binding by itself.

**D5. Certificates are never stored with their private key.**

| Item | In the repository? | Rule |
|------|--------------------|------|
| IdP public certificate | Yes, as a file | Public by nature; compare by fingerprint |
| Org-generated signing certificate | No | Recreated per org; the IdP is updated afterwards |
| Private keys | Never | Not retrievable through the API; never committed |
| Fingerprints and expiry dates | Yes, in the binding | Used by the expiry and drift checks |

**D6. Certificate checks fail early.** A scheduled check compares fingerprints with the binding and fails when a certificate expires within a configured window (for example 30 days). A passing check proves the certificate is current. It does not prove that anyone can sign in.

## 4. Flow

```mermaid
flowchart TD
  A[Environment created or refreshed] --> B{Scratch org?}
  B -- yes --> C[CLI authentication only, optional disposable test IdP]
  B -- no --> D[Re-read org ID and endpoint values]
  D --> E{Match the binding?}
  E -- no --> F[Stop, review, update binding]
  E -- yes --> G[Check certificate fingerprints and expiry]
  G --> H{Within window or changed?}
  H -- yes --> I[Fail, renew certificate, update IdP]
  H -- no --> J[Compare configuration with baseline]
  J --> K[Verify real sign-in separately]
```

## 5. What is not covered

- Actual sign-in is not verified by any step above.
- Whether `SamlSsoConfig` deploys cleanly into a scratch org is untested.
- IdP-side changes are performed by the IdP owner and are outside this repository.
- OpenID Connect providers are not discussed.

## 6. References

- Metadata API: `SamlSsoConfig` and `Certificate` types, Scratch Org Settings, Scratch Org Definition File (Salesforce developer documentation).
- Salesforce Help: "Update Your SAML SSO IdP Configuration After a Login or Site URL Change".
