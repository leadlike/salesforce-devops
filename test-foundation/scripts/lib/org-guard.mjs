import { runSf, parseJson } from './sf.mjs';

const same = (a, b) => a.slice(0, 15).toLowerCase() === b.slice(0, 15).toLowerCase();

/**
 * Fail-closed identity check of the target org. The alias is never trusted by itself:
 * the Org Id the CLI actually resolved must equal the expected one, and the org must be a sandbox.
 * Any ambiguity returns ok:false.
 */
export async function verifyTargetOrg({ alias, expectedOrgId, runner }) {
  const reasons = [];
  if (!alias) return { ok: false, reasons: ['no target org alias given'] };
  if (!expectedOrgId) return { ok: false, reasons: ['no expected Org Id given (--expected-org-id or config/gate.local.json); refusing to infer it from the alias'] };

  const display = await runSf(['org', 'display', '--target-org', alias, '--json'], { runner });
  const info = parseJson(display.stdout)?.result;
  if (display.code !== 0 || !info?.id) return { ok: false, reasons: [`cannot resolve alias "${alias}" with sf org display (exit ${display.code})`] };
  if (!same(info.id, expectedOrgId)) reasons.push(`Org Id mismatch: alias "${alias}" resolves to ${info.id}, expected ${expectedOrgId}`);

  const query = await runSf(['data', 'query', '--query', 'SELECT Id, IsSandbox, Name FROM Organization', '--target-org', alias, '--json'], { runner });
  const record = parseJson(query.stdout)?.result?.records?.[0];
  if (query.code !== 0 || !record) reasons.push('cannot read the Organization record to confirm this is a sandbox');
  else if (record.IsSandbox !== true) reasons.push('target org is NOT a sandbox (IsSandbox=false); the gate never runs against production');

  return { ok: reasons.length === 0, reasons, org: { id: info.id, username: info.username, instanceUrl: info.instanceUrl, name: record?.Name } };
}
