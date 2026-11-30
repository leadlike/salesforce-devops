import { readdirSync, readFileSync, existsSync, statSync } from 'node:fs';
import { join, basename } from 'node:path';
import { scanClass, scanTrigger } from './apex-scan.mjs';

function* walk(dir) {
  if (!existsSync(dir)) return;
  for (const entry of readdirSync(dir)) {
    const full = join(dir, entry);
    if (statSync(full).isDirectory()) yield* walk(full);
    else yield full;
  }
}

function xmlValue(xml, tag) {
  const m = xml.match(new RegExp(`<${tag}>([^<]*)</${tag}>`));
  return m ? m[1].trim() : null;
}

/** Reads sfdx-project.json and returns the package directory roots, relative to `root`. */
export function packageDirectories(root) {
  const file = join(root, 'sfdx-project.json');
  if (!existsSync(file)) throw new Error(`sfdx-project.json not found in ${root}`);
  const project = JSON.parse(readFileSync(file, 'utf8'));
  return (project.packageDirectories ?? []).map((p) => p.path);
}

/** Inventory of the source project: Apex classes, triggers, flows, flow tests and LWC bundles. */
export function loadSource(root) {
  const classes = [];
  const triggers = [];
  const flows = [];
  const flowTests = [];
  const lwc = [];

  for (const dirName of packageDirectories(root)) {
    const dir = join(root, dirName);
    for (const file of walk(dir)) {
      const name = basename(file);
      if (name.endsWith('.cls')) {
        classes.push({ ...scanClass(name.replace(/\.cls$/, ''), readFileSync(file, 'utf8')), file });
      } else if (name.endsWith('.trigger')) {
        const info = scanTrigger(readFileSync(file, 'utf8'));
        if (info) triggers.push({ ...info, file });
      } else if (name.endsWith('.flow-meta.xml')) {
        const xml = readFileSync(file, 'utf8');
        flows.push({
          name: name.replace(/\.flow-meta\.xml$/, ''),
          status: xmlValue(xml, 'status'),
          processType: xmlValue(xml, 'processType'),
          triggerType: xmlValue(xml, 'triggerType'),
          file
        });
      } else if (name.endsWith('.flowtest-meta.xml')) {
        const xml = readFileSync(file, 'utf8');
        flowTests.push({ name: name.replace(/\.flowtest-meta\.xml$/, ''), flowApiName: xmlValue(xml, 'flowApiName'), file });
      } else if (/[\\/]lwc[\\/]/.test(file) && name.endsWith('.js-meta.xml')) {
        const bundle = name.replace(/\.js-meta\.xml$/, '');
        lwc.push({ name: bundle, hasJest: existsSync(join(file, '..', '__tests__')), file });
      }
    }
  }
  const sort = (list) => list.sort((a, b) => a.name.localeCompare(b.name));
  return { classes: sort(classes), triggers: sort(triggers), flows: sort(flows), flowTests: sort(flowTests), lwc: sort(lwc) };
}
