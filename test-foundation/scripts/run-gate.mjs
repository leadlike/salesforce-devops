#!/usr/bin/env node
// Usage:
//   node scripts/run-gate.mjs --target-org <alias> --expected-org-id <00D...> [--mode suite|local|specified]
//                             [--deploy-source] [--skip-analyzer] [--skip-jest]
// Exit code is a bit mask; see EXIT in lib/gate.mjs and the README.
import { resolve } from 'node:path';
import { runGate, EXIT } from './lib/gate.mjs';

const args = process.argv.slice(2);
const value = (name) => (args.includes(name) ? args[args.indexOf(name) + 1] : undefined);
const has = (name) => args.includes(name);

const alias = value('--target-org');
if (!alias) {
  console.error('--target-org <alias> is required. The gate never guesses a target.');
  process.exit(EXIT.CONFIG_ERROR);
}

const summary = await runGate({
  root: resolve('.'),
  alias,
  expectedOrgId: value('--expected-org-id'),
  mode: value('--mode') ?? 'suite',
  deploySource: has('--deploy-source'),
  skipAnalyzer: has('--skip-analyzer'),
  skipJest: has('--skip-jest')
});
console.log(JSON.stringify(summary, null, 2));
process.exit(summary.exitCode);
