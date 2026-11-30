import test from 'node:test';
import assert from 'node:assert/strict';
import { productionOrigin } from '../src/production-origin.js';

test('production origins require HTTPS with a public hostname and no request components', () => {
  assert.equal(productionOrigin('https://Payroll.Example.com/', 'FRONTEND_URL'), 'https://payroll.example.com');
  for (const value of [
    undefined, '', 'http://payroll.example.com', 'https://localhost',
    'https://localhost.', 'https://backend.local', 'https://127.0.0.1',
    'https://[::1]', 'https://0x7f000001', 'https://private.internal',
    'https://user:password@payroll.example.com', 'https://payroll.example.com/api',
    'https://payroll.example.com/?query', 'https://payroll.example.com/#fragment',
  ]) {
    assert.throws(() => productionOrigin(value, 'API_BASE_URL'), /API_BASE_URL must be a public HTTPS origin/);
  }
});
