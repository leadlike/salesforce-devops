const HEADER = '<?xml version="1.0" encoding="UTF-8"?>\n<ApexTestSuite xmlns="http://soap.sforce.com/2006/04/metadata">\n';

/** Deterministic ApexTestSuite metadata: sorted, no timestamps, so Git diffs show only real changes. */
export function renderSuiteXml(classNames) {
  const unique = [...new Set(classNames)].sort((a, b) => a.localeCompare(b));
  const body = unique.map((n) => `    <testClassName>${n}</testClassName>\n`).join('');
  return `${HEADER}${body}</ApexTestSuite>\n`;
}
