#!/usr/bin/env node
import { readFileSync, writeFileSync, existsSync, mkdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { loadSource } from './lib/source.mjs';
import { discoverTests } from './lib/discovery.mjs';
import { renderSuiteXml } from './lib/suite.mjs';

const root = resolve(process.argv[2] ?? '.');
const config = JSON.parse(readFileSync(join(root, 'config/gate.config.json'), 'utf8'));
const discovery = discoverTests(loadSource(root), config);
if (discovery.included.length === 0) {
  console.error('No test class discovered: refusing to write an empty suite.');
  process.exit(64);
}
const target = join(root, config.suiteFile);
mkdirSync(dirname(target), { recursive: true });
const next = renderSuiteXml(discovery.included);
const changed = !existsSync(target) || readFileSync(target, 'utf8') !== next;
if (changed) writeFileSync(target, next);

console.log(JSON.stringify({ suite: config.suiteName, file: config.suiteFile, changed, discovered: discovery.discovered.length, included: discovery.included, excluded: discovery.excluded, suspicious: discovery.suspicious }, null, 2));
