import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fileURLToPath } from 'node:url';
import { loadSource } from '../lib/source.mjs';
import { discoverTests, mapComponentsToTests } from '../lib/discovery.mjs';
import { renderSuiteXml } from '../lib/suite.mjs';

const root = fileURLToPath(new URL('./fixtures/project', import.meta.url));
const source = loadSource(root);

test('source inventory finds classes, triggers, flows and LWC bundles', () => {
  assert.equal(source.classes.length, 6);
  assert.equal(source.triggers.length, 2);
  assert.equal(source.flows.length, 3);
  assert.deepEqual(source.lwc.map((b) => [b.name, b.hasJest]), [['noJest', false], ['withJest', true]]);
});

test('discovery reports discovered, included and excluded classes with reasons', () => {
  const d = discoverTests(source, {});
  assert.deepEqual(d.discovered, ['AccountServiceTest', 'LegacyAllDataTest', 'TestUtil']);
  assert.deepEqual(d.included, ['AccountServiceTest', 'LegacyAllDataTest']);
  assert.equal(d.excluded.length, 1);
  assert.equal(d.excluded[0].name, 'TestUtil');
  assert.match(d.excluded[0].reason, /without any test method/);
});

test('a class named like a test but lacking @IsTest is flagged, never included', () => {
  const d = discoverTests(source, {});
  assert.deepEqual(d.suspicious.map((s) => s.name), ['MislabelledTest']);
  assert.ok(!d.included.includes('MislabelledTest'));
});

test('excludeClassPatterns removes a test from the suite with a stated reason', () => {
  const d = discoverTests(source, { excludeClassPatterns: ['^Legacy'] });
  assert.ok(!d.included.includes('LegacyAllDataTest'));
  assert.match(d.excluded.find((e) => e.name === 'LegacyAllDataTest').reason, /excludeClassPatterns/);
});

test('a test added later is discovered without touching any list', () => {
  const extended = { ...source, classes: [...source.classes, { name: 'BrandNewTest', isTest: true, testMethodCount: 1, seeAllData: false, identifiers: new Set() }] };
  assert.ok(discoverTests(extended, {}).included.includes('BrandNewTest'));
});

test('mapping distinguishes referenced, convention-only and none', () => {
  const m = mapComponentsToTests(source, {});
  const byName = Object.fromEntries([...m.classes, ...m.triggers].map((r) => [r.component, r]));
  assert.equal(byName.AccountService.basis, 'referenced');
  assert.deepEqual(byName.AccountService.tests, ['AccountServiceTest']);
  assert.equal(byName.Orphan.basis, 'none');
  assert.equal(byName.AccountAuditTrigger.basis, 'none');
});

test('suite XML is sorted, de-duplicated and stable', () => {
  const a = renderSuiteXml(['B', 'A', 'B']);
  assert.equal(a, renderSuiteXml(['A', 'B']));
  assert.ok(a.indexOf('<testClassName>A<') < a.indexOf('<testClassName>B<'));
  assert.equal((a.match(/<testClassName>B</g) ?? []).length, 1);
});
