import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const packagePath = fileURLToPath(new URL('.', import.meta.url));
const buildPath = fileURLToPath(new URL('.build/', import.meta.url));
const result = spawnSync('swift', [
  'test', '--disable-sandbox',
  '--cache-path', `${buildPath}Cache`,
  '--config-path', `${buildPath}Configuration`,
  '--security-path', `${buildPath}Security`,
], {
  cwd: packagePath,
  env: {
    ...process.env,
    CLANG_MODULE_CACHE_PATH: `${buildPath}ModuleCache`,
    SWIFTPM_MODULECACHE_OVERRIDE: `${buildPath}ModuleCache`,
  },
  encoding: 'utf8',
  timeout: 180_000,
  maxBuffer: 8 * 1024 * 1024,
});

const output = (result.stdout ?? '') + (result.stderr ?? '');
process.stdout.write(output);
if (result.error) {
  console.error(result.error.message);
  process.exit(1);
}
if (result.status !== 0) process.exit(result.status ?? 1);

const summary = [...output.matchAll(/Executed (\d+) tests?, with (\d+) failures?/g)].at(-1);
if (!summary || Number(summary[1]) === 0 || Number(summary[2]) !== 0) {
  console.error('Brak potwierdzenia wykonania testów XCTest bez błędów.');
  process.exit(1);
}
console.log(`Tests: ${summary[1]} passed`);
