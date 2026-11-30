import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile,readdir} from 'node:fs/promises';
const root=new URL('../../',import.meta.url);
test('runtime code contains no inherited company endpoints or employee overrides',async()=>{
 for(const name of ['lib/services/neon_api.dart','lib/services/app_service.dart','backend/.env.example','web/firebase-messaging-sw.js']){
  const text=await readFile(new URL(name,root),'utf8');
  assert.doesNotMatch(text,/hasani[a-z-]*\.onrender\.com|hasanibooks\.com|hasanibooks\.acc/iu,name);
 }
 const payroll=await readFile(new URL('lib/services/payroll_calculation_service.dart',root),'utf8');
 assert.doesNotMatch(payroll,/BLK011|HED1016|HED1007/);
 const socso=await readFile(new URL('lib/services/attendance_payroll_service.dart',root),'utf8');
 assert.match(socso,/_fixedSocsoEmployeeById\s*=\s*\{\}/);
 const migration=await readFile(new URL('backend/migrations/20261107_salary_report_branch_assignments.sql',root),'utf8');
 assert.doesNotMatch(migration,/BAS025|INSERT INTO/i);
});
