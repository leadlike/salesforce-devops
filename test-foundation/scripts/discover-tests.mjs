#!/usr/bin/env node
import { readFileSync, existsSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { loadSource } from './lib/source.mjs';
import { discoverTests } from './lib/discovery.mjs';

const root = resolve(process.argv[2] ?? '.');
const configFile = join(root, 'config/gate.config.json');
const config = existsSync(configFile) ? JSON.parse(readFileSync(configFile, 'utf8')) : {};
const result = discoverTests(loadSource(root), config);
console.log(JSON.stringify(result, null, 2));
