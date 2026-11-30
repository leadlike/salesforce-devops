// Source inspection of Apex. This is a lexical scanner, not a compiler: it is accurate enough to
// discover tests, SeeAllData and triggers, and it never claims more than that.

/** Removes // and block comments while leaving string literals untouched. */
export function stripComments(source) {
  let out = '';
  let i = 0;
  while (i < source.length) {
    const c = source[i];
    const n = source[i + 1];
    if (c === "'") {
      out += c;
      i++;
      while (i < source.length && source[i] !== "'") {
        if (source[i] === '\\') {
          out += source[i++];
        }
        out += source[i++] ?? '';
      }
      out += source[i++] ?? '';
    } else if (c === '/' && n === '/') {
      while (i < source.length && source[i] !== '\n') i++;
    } else if (c === '/' && n === '*') {
      i += 2;
      while (i < source.length && !(source[i] === '*' && source[i + 1] === '/')) {
        if (source[i] === '\n') out += '\n';
        i++;
      }
      i += 2;
    } else {
      out += c;
      i++;
    }
  }
  return out;
}

const IDENTIFIER = /[A-Za-z_][A-Za-z0-9_]*/g;

/** @returns {{name, isTest, testMethodCount, seeAllData, identifiers:Set<string>}} */
export function scanClass(name, source) {
  const code = stripComments(source);
  const classIndex = code.search(/\bclass\b/i);
  const header = classIndex === -1 ? '' : code.slice(0, classIndex);
  const body = classIndex === -1 ? code : code.slice(classIndex);

  const isTest = /@isTest\b/i.test(header);
  const methodAnnotations = [...body.matchAll(/@isTest\b(\s*\([^)]*\))?\s*(?:(?:private|public|global|static)\s+)*void\b/gi)];
  const legacy = [...body.matchAll(/\btestMethod\b/gi)];
  const seeAll = /@isTest\s*\(\s*[^)]*\bseeAllData\s*=\s*true\b[^)]*\)/i.test(code);

  const identifiers = new Set(code.match(IDENTIFIER) ?? []);
  return {
    name,
    isTest,
    testMethodCount: methodAnnotations.length + legacy.length,
    seeAllData: seeAll,
    identifiers
  };
}

/** @returns {{name, object, events:string[]}|null} */
export function scanTrigger(source) {
  const code = stripComments(source);
  const match = code.match(/\btrigger\s+([A-Za-z_][A-Za-z0-9_]*)\s+on\s+([A-Za-z_][A-Za-z0-9_]*)\s*\(([^)]*)\)/i);
  if (!match) return null;
  return {
    name: match[1],
    object: match[2],
    events: match[3].split(',').map((e) => e.trim().toLowerCase()).filter(Boolean)
  };
}
