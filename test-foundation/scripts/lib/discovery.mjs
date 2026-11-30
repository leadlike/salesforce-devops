/**
 * Test discovery from source. A class is a test when it carries a class-level @IsTest.
 * Naming conventions are only a discovery aid: they are reported as suspicious when they disagree
 * with the annotation, and never decide inclusion on their own.
 */
export function discoverTests(source, config = {}) {
  const excludePatterns = (config.excludeClassPatterns ?? []).map((p) => new RegExp(p));
  const conventions = (config.testNamePatterns ?? ['Test$', '_Test$']).map((p) => new RegExp(p));

  const discovered = source.classes.filter((c) => c.isTest).map((c) => c.name);
  const included = [];
  const excluded = [];

  for (const cls of source.classes.filter((c) => c.isTest)) {
    const pattern = excludePatterns.find((p) => p.test(cls.name));
    if (pattern) {
      excluded.push({ name: cls.name, reason: `matches excludeClassPatterns ${pattern}` });
    } else if (cls.testMethodCount === 0) {
      excluded.push({ name: cls.name, reason: 'test utility: @IsTest class without any test method' });
    } else {
      included.push(cls.name);
    }
  }

  const suspicious = source.classes
    .filter((c) => !c.isTest && conventions.some((p) => p.test(c.name)))
    .map((c) => ({ name: c.name, reason: 'name follows the test convention but the class has no class-level @IsTest' }));

  return {
    discovered: discovered.sort(),
    included: included.sort(),
    excluded: excluded.sort((a, b) => a.name.localeCompare(b.name)),
    suspicious
  };
}

/**
 * Production components (non-test classes and triggers) and the tests that reference them.
 * "referenced" means the test source mentions the component name: a strong hint, not proof of coverage.
 * "convention" means only the name matches. Real coverage comes from executing the tests.
 */
export function mapComponentsToTests(source, config = {}) {
  const tests = source.classes.filter((c) => c.isTest && c.testMethodCount > 0);
  const productionClasses = source.classes.filter((c) => !c.isTest);
  const suffixes = ['Test', '_Test', 'Tests'];

  const mapOne = (name) => {
    const referenced = tests.filter((t) => t.identifiers.has(name)).map((t) => t.name);
    const byConvention = tests.filter((t) => suffixes.some((s) => t.name === `${name}${s}`)).map((t) => t.name);
    const basis = referenced.length ? 'referenced' : byConvention.length ? 'convention' : 'none';
    return { component: name, tests: [...new Set([...referenced, ...byConvention])].sort(), basis };
  };

  return {
    classes: productionClasses.map((c) => mapOne(c.name)),
    triggers: source.triggers.map((t) => mapOne(t.name))
  };
}
