import { spawn } from 'node:child_process';

/**
 * Runs the Salesforce CLI without a shell (arguments are never interpreted by a shell).
 * `runner` is injectable so the gate is testable without a CLI or an org.
 * @returns {Promise<{code:number, stdout:string, stderr:string}>}
 */
export function runSf(args, { runner = defaultRunner, cwd } = {}) {
  return runner('sf', args, { cwd });
}

function defaultRunner(command, args, { cwd } = {}) {
  return new Promise((resolve) => {
    const child = spawn(command, args, { cwd, shell: false });
    let stdout = '';
    let stderr = '';
    child.stdout.on('data', (d) => (stdout += d));
    child.stderr.on('data', (d) => (stderr += d));
    child.on('error', (error) => resolve({ code: 127, stdout, stderr: `${stderr}${error.message}` }));
    child.on('close', (code) => resolve({ code: code ?? 1, stdout, stderr }));
  });
}

export function parseJson(text) {
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}
