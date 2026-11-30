import test from 'node:test';
import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {createServer} from 'node:net';
import {once} from 'node:events';
import {randomBytes} from 'node:crypto';
import {fileURLToPath} from 'node:url';
import pg from 'pg';
import bcrypt from 'bcryptjs';
import {dropFixtureDatabase} from './fixtures/database-cleanup.js';

test('clean company installation starts, authenticates its administrator and exposes no imported records', {
 skip:!process.env.BOOTSTRAP_TEST_DATABASE_URL,
},async()=>{
 const url=new URL(process.env.BOOTSTRAP_TEST_DATABASE_URL);
 assert.ok(['127.0.0.1','localhost'].includes(url.hostname));
 assert.equal(url.pathname,'/albaik_bootstrap_test');
 const bootstrap=new pg.Pool({connectionString:url.toString()});
 await bootstrap.query('CREATE DATABASE albaik_company_startup_test');
 url.pathname='/albaik_company_startup_test';
 const cwd=fileURLToPath(new URL('../',import.meta.url));
 const password=randomBytes(24).toString('hex');
 const rotatedPassword=randomBytes(24).toString('hex');
 const listener=createServer().listen(0,'127.0.0.1');
 await once(listener,'listening');
 const {port:renderPort}=listener.address();
 listener.close();
 await once(listener,'close');
 const frontend='https://payroll.example.test';
 const env={...process.env,NODE_ENV:'production',DATABASE_URL:url.toString(),JWT_SECRET:randomBytes(32).toString('hex'),ADMIN_EMAIL:'admin@example.test',ADMIN_PASSWORD:password,PORT:String(renderPort),FRONTEND_URL:frontend};
 let server;
 const launch=(script)=>spawn(process.execPath,[script],{cwd,env,stdio:['ignore','pipe','pipe']});
 try{
  const initialize=async(expectedExit=0)=>{
   const init=launch('scripts/init-clean-database.js');
   let errors='';
   init.stderr.on('data',chunk=>errors+=chunk);
   init.stdout.resume();
   assert.equal(await new Promise(resolve=>init.once('exit',resolve)),expectedExit,errors);
   return errors;
  };
  const database=new pg.Pool({connectionString:url.toString()});
  try {
   await database.query("CREATE SCHEMA other_company; CREATE TABLE other_company.records (id integer)");
   assert.match(await initialize(1), /existing relations/);
   assert.equal((await database.query("SELECT to_regclass('public.company_installation') AS marker")).rows[0].marker,null);
   await database.query("DROP TABLE other_company.records; DROP SCHEMA other_company");
   // Simultaneous deploys must create exactly one installation.
   await Promise.all([initialize(),initialize()]);
   await database.query("UPDATE public.company_installation SET company_slug='other-company'");
   assert.match(await initialize(1), /not registered to NEW COMPANY/);
   assert.equal((await database.query("SELECT company_slug FROM public.company_installation")).rows[0].company_slug,'other-company');
   await database.query("UPDATE public.company_installation SET company_slug='kursus-new-company'");
   await database.query("INSERT INTO public.branches (id,name) VALUES ('ABSETUP','Setup fixture')");
   for (let round = 0; round < 3; round++) {
    await initialize();
    assert.equal((await database.query("SELECT name FROM public.branches WHERE id='ABSETUP'")).rows[0]?.name,'Setup fixture');
   }
   await database.query("DELETE FROM public.branches WHERE id='ABSETUP'");
  } finally {
   await database.end();
  }
  const migration=launch('scripts/migrate-administration.js');
  migration.stdout.resume();migration.stderr.resume();
  assert.equal((await once(migration,'exit'))[0],0);
  server=launch('src/server.js');
  let logs='';server.stdout.on('data',chunk=>logs+=chunk);server.stderr.resume();
  let port;
  for(let i=0;i<80;i++){
   port=/PORT:\s*(\d+)/.exec(logs)?.[1];
   if(port && port!=='0')break;
   await new Promise(resolve=>setTimeout(resolve,100));
  }
  assert.equal(Number(port),renderPort,'API must listen on the configured PORT');
  const base='http://127.0.0.1:'+port;
  const health=await fetch(base+'/health');
  assert.equal(health.status,200);
  assert.equal((await health.json()).database,'connected');
  const preflight=(origin)=>fetch(base+'/api/auth/login',{method:'OPTIONS',headers:{
   Origin:origin,'Access-Control-Request-Method':'POST','Access-Control-Request-Headers':'content-type',
  }});
  const allowed=await preflight(frontend);
  assert.equal(allowed.status,200);
  assert.equal(allowed.headers.get('access-control-allow-origin'),frontend);
  const denied=await preflight('http://127.0.0.1:8081');
  assert.equal(denied.status,403);
  assert.equal(denied.headers.get('access-control-allow-origin'),null);
  const res=await fetch(base+'/api/auth/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username:'ADMIN',password})});
  assert.equal(res.status,200);
  const body=await res.json();assert.equal(body.ok,true);assert.ok(body.accessToken);
  for(const table of ['employees','payroll','branches']){
   const response=await fetch(base+'/api/data/'+table+'?select=*',{headers:{Authorization:'Bearer '+body.accessToken}});
   assert.equal(response.status,200);assert.deepEqual(await response.json(),[]);
  }
  assert.equal((await fetch(base+'/api/data/employees?select=*')).status,401);
  const databaseAfterStartup=new pg.Pool({connectionString:url.toString()});
  try {
   const hash=await bcrypt.hash(rotatedPassword, 4);
   await databaseAfterStartup.query(`UPDATE public.app_user SET "passwordHash"=$1 WHERE username='ADMIN'`,[hash]);
   const requestLogin=(password)=>fetch(base+'/api/auth/login',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({username:'abrequests',password})});
   assert.equal((await requestLogin(password)).status,401);
   const current=await requestLogin(rotatedPassword);
   assert.equal(current.status,200);
   const scoped=await current.json();
   assert.equal(scoped.user.staffScope,'requests');
   const scopedHeaders={Authorization:'Bearer '+scoped.accessToken};
   const me=await fetch(base+'/api/auth/me',{headers:scopedHeaders});
   assert.equal(me.status,200);
   assert.equal((await me.json()).user.username,'abrequests');
   for(const path of ['/api/daily-reports','/api/leave-requests','/api/data/overtime_requests']){
    assert.equal((await fetch(base+path,{headers:scopedHeaders})).status,200);
   }
   for(const path of ['/api/admin/dashboard/overview','/api/data/payroll','/api/data/employees']){
    assert.equal((await fetch(base+path,{headers:scopedHeaders})).status,403);
   }
   for(let attempt=0;attempt<9;attempt++){
    assert.equal((await requestLogin('incorrect-fixture-password')).status,401);
   }
   assert.equal((await requestLogin('incorrect-fixture-password')).status,429);
  } finally {
   await databaseAfterStartup.end();
  }
 }finally{
  if(server && server.exitCode===null){const exited=new Promise(resolve=>server.once('exit',resolve));server.kill('SIGTERM');await exited;}
  await dropFixtureDatabase(bootstrap,'albaik_company_startup_test');await bootstrap.end();
 }
});
