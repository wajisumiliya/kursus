import test from 'node:test';
import assert from 'node:assert/strict';
import {verifyCompanyDatabase} from '../src/company-database.js';
const pool=(marker,rows)=>({async query(sql){return {rows:sql.includes('to_regclass')?[{marker}]:rows};}});
test('NEW COMPANY refuses an unmarked existing database',async()=>{
 await assert.rejects(verifyCompanyDatabase(pool(null,[])),/Initialize an empty NEW COMPANY database/);
});
test('NEW COMPANY refuses another company database and accepts only its own marker',async()=>{
 await assert.rejects(verifyCompanyDatabase(pool('company_installation',[{company_slug:'another-company'}])),/not registered to NEW COMPANY/);
 await verifyCompanyDatabase(pool('company_installation',[{company_slug:'kursus-new-company'}]));
});
