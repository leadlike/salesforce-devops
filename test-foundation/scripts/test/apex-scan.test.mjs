import { test } from 'node:test';
import assert from 'node:assert/strict';
import { stripComments, scanClass, scanTrigger } from '../lib/apex-scan.mjs';

test('comments are stripped but string literals survive', () => {
  const code = stripComments("String s = '// not a comment'; // real comment\n/* block\n @IsTest */ Integer i;");
  assert.ok(code.includes("'// not a comment'"));
  assert.ok(!code.includes('real comment'));
  assert.ok(!code.includes('@IsTest'));
});

test('a class-level @IsTest is detected and annotated methods are counted', () => {
  const info = scanClass('A', '@IsTest private class A { @IsTest static void a(){} @IsTest(isParallel=true) private static void b(){} }');
  assert.equal(info.isTest, true);
  assert.equal(info.testMethodCount, 2);
  assert.equal(info.seeAllData, false);
});

test('@IsTest inside a comment does not make a class a test', () => {
  const info = scanClass('P', '// @IsTest\npublic class P { /* @IsTest static void x(){} */ }');
  assert.equal(info.isTest, false);
  assert.equal(info.testMethodCount, 0);
});

test('SeeAllData=true and legacy testMethod are detected', () => {
  const info = scanClass('L', '@IsTest(SeeAllData=true) private class L { static testMethod void t(){} }');
  assert.equal(info.seeAllData, true);
  assert.equal(info.testMethodCount, 1);
});

test('SeeAllData=false is not flagged', () => {
  assert.equal(scanClass('Q', '@IsTest(SeeAllData=false) private class Q {}').seeAllData, false);
});

test('a method-level @IsTest does not make the outer class a test', () => {
  const info = scanClass('M', 'public class M { @IsTest static void t(){} }');
  assert.equal(info.isTest, false);
});

test('trigger name, object and events are extracted', () => {
  const t = scanTrigger('trigger T on Account (before insert, After Update) { }');
  assert.deepEqual(t, { name: 'T', object: 'Account', events: ['before insert', 'after update'] });
  assert.equal(scanTrigger('public class X {}'), null);
});
