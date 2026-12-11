// Run the actual browser HTTP module against the running Docker API.
// Only browser storage/events are provided by this harness; responses are real HTTP.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const ts = require('../Frontend/node_modules/typescript');
const source = fs.readFileSync('Frontend/src/api/client.ts', 'utf8');
const code = ts.transpileModule(source, {compilerOptions:{module:ts.ModuleKind.CommonJS,target:ts.ScriptTarget.ES2022}}).outputText;
const storage = new Map();
let unauthorized = 0;
const context = {exports:{}, AbortSignal, Event,
  sessionStorage:{getItem:key=>storage.get(key)??null,setItem:(key,value)=>storage.set(key,value),removeItem:key=>storage.delete(key)},
  window:{dispatchEvent:event=>{if(event.type==='samurai:unauthorized')unauthorized++;}},
  fetch:(path,options)=>fetch(`http://localhost:8088${path}`,options)};
vm.runInNewContext(code,context);
const {request,SESSION_KEY} = context.exports;
(async()=>{
  storage.set(SESSION_KEY,'expired-test-token');
  await assert.rejects(request('/me'),error=>error.status===401);
  assert.equal(storage.has(SESSION_KEY),false);
  assert.equal(unauthorized,1);
  const login=`client${Date.now()}`;
  const auth=await request('/auth/register',{method:'POST',body:{login,name:'Проверка HTTP-клиента',password:'ClientTestPassword!'}});
  storage.set(SESSION_KEY,auth.accessToken);
  assert.equal((await request('/me')).login,login);
  const room=await request('/games',{method:'POST',body:{maxPlayers:4}});
  assert.equal((await request(`/games/${room.gameId}/state`)).status,'waiting');
  assert.equal(await request(`/games/${room.gameId}/players/me`,{method:'DELETE'}),null);
  await assert.rejects(request('/not-a-route'),error=>error.status===404);
  console.log('PASS: real HTTP client — 401/session clearing, registration, authenticated reads, create, DELETE 204, empty 404');
})().catch(error=>{console.error(error);process.exitCode=1;});
