import test from 'node:test';
import assert from 'node:assert/strict';
import {readFile} from 'node:fs/promises';
test('web starter has no inherited Firebase project and push is opt-in',async()=>{
 const root=new URL('../../',import.meta.url);
 const options=await readFile(new URL('lib/firebase_options.dart',root),'utf8');
 assert.ok(!options.includes('apiKey:'));
 assert.ok(!options.includes('projectId:'));
 assert.match(await readFile(new URL('lib/main.dart',root),'utf8'),/ENABLE_FIREBASE.*defaultValue: false/);
});
