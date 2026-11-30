#!/usr/bin/env node
// Usage: node scripts/governance-report.mjs [projectRoot] [--coverage path/to/apex-test-result.json] [--out dir]
import { readFileSync, writeFileSync, existsSync, mkdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { loadSource } from './lib/source.mjs';
import { buildGovernanceReport, renderMarkdown } from './lib/governance.mjs';
import { parseCoverage } from './lib/results.mjs';

const args = process.argv.slice(2);
const flag = (name) => (args.includes(name) ? args[args.indexOf(name) + 1] : undefined);
const root = resolve(args.find((a, i) => !a.startsWith('--') && !args[i - 1]?.startsWith('--')) ?? '.');
const outDir = resolve(root, flag('--out') ?? 'test-results');

const config = JSON.parse(readFileSync(join(root, 'config/gate.config.json'), 'utf8'));
const exceptionsFile = join(root, 'config/exceptions.json');
const exceptions = existsSync(exceptionsFile) ? JSON.parse(readFileSync(exceptionsFile, 'utf8')).exceptions ?? [] : [];
const coverageFile = flag('--coverage');
const coverage = coverageFile ? parseCoverage(JSON.parse(readFileSync(resolve(coverageFile), 'utf8'))) : null;

const report = buildGovernanceReport({ source: loadSource(root), config, exceptions, coverage });
mkdirSync(outDir, { recursive: true });
writeFileSync(join(outDir, 'governance-report.json'), JSON.stringify(report, null, 2));
writeFileSync(join(outDir, 'governance-report.md'), renderMarkdown(report));
console.log(renderMarkdown(report));
process.exit(report.summary.violations > 0 ? 4 : 0);
