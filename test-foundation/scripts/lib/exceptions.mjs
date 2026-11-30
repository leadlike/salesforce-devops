/**
 * Reviewable exceptions. Every exception needs an owner, a reason and an expiry date; an expired
 * exception stops suppressing and is itself reported, so exceptions cannot silently become permanent.
 *
 * Shape: { check, component?, rule?, file?, reason, owner, expires: "YYYY-MM-DD" }
 */
export function validateException(entry) {
  const missing = ['check', 'reason', 'owner', 'expires'].filter((k) => !entry[k]);
  if (missing.length) return `exception is missing ${missing.join(', ')}`;
  if (Number.isNaN(Date.parse(entry.expires))) return `exception has an invalid expiry date: ${entry.expires}`;
  return null;
}

export function isActive(entry, now = new Date()) {
  return new Date(`${entry.expires}T23:59:59Z`) >= now;
}

/** Finds an unexpired exception covering this finding, or null. */
export function findException(exceptions, check, attributes, now = new Date()) {
  return (
    exceptions.find(
      (e) =>
        e.check === check &&
        isActive(e, now) &&
        (e.component === undefined || e.component === attributes.component) &&
        (e.rule === undefined || e.rule === attributes.rule) &&
        (e.file === undefined || (attributes.file ?? '').endsWith(e.file))
    ) ?? null
  );
}

/** Problems with the exception list itself: malformed entries and expired entries. */
export function auditExceptions(exceptions, now = new Date()) {
  const findings = [];
  for (const entry of exceptions) {
    const invalid = validateException(entry);
    if (invalid) findings.push({ id: 'EXCEPTION_INVALID', severity: 'violation', component: entry.component ?? entry.check, message: invalid });
    else if (!isActive(entry, now)) {
      findings.push({
        id: 'EXCEPTION_EXPIRED',
        severity: 'violation',
        component: entry.component ?? entry.file ?? entry.check,
        message: `exception for ${entry.check} expired on ${entry.expires} (owner ${entry.owner}); renew it with a new review or fix the cause`
      });
    }
  }
  return findings;
}
