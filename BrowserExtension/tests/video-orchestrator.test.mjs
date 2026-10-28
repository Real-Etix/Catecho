import test from 'node:test';
import assert from 'node:assert/strict';
const mod=await import('../video-orchestrator.mjs').catch(()=>({}));
const id='12345678-1234-4234-8234-123456789abc',sourceURL='https://www.youtube.com/watch?v=XSfmOH_xVSU';
function event(){const listeners=new Set();return {addListener:f=>listeners.add(f),removeListener:f=>listeners.delete(f),emit:(...args)=>[...listeners].forEach(f=>f(...args))};}
function fake({permission=true,read={state:'success',duration:60,transcript:{sourceURL}},create,claimError=false}={}){
 const calls=[],tabs=new Map([[8,{id:8,url:`chrome-extension://own/video-job.html#${id}`}]]);
 const native={onMessage:event(),onDisconnect:event(),postMessage(message){calls.push(message);queueMicrotask(()=>native.onMessage.emit({operation:message.operation,ok:!(claimError&&message.operation==='claim'),...(message.operation==='claim'?{request:{jobID:id,sourceURL,expiresAt:Date.now()/1000+180}}:{}),...(message.operation==='status'?{cancelled:false}:{})}));},disconnect(){calls.push('disconnect');}};
 const page={sender:{id:'own',url:`chrome-extension://own/video-job.html#${id}`,tab:{id:8}},onMessage:event(),onDisconnect:event(),postMessage:m=>calls.push(['page',m])};
 const api={runtime:{id:'own',connectNative:()=>native,getURL:path=>`chrome-extension://own/${path}`},permissions:{contains:async()=>permission},tabs:{create:async value=>{const tab=create?await create(value):{id:9,url:value.url};tabs.set(tab.id,tab);return tab;},get:async tabID=>{if(!tabs.has(tabID))throw Error();return tabs.get(tabID);},remove:async tabID=>{calls.push(['remove',tabID]);tabs.delete(tabID);api.tabs.onRemoved.emit(tabID,{});},onUpdated:event(),onRemoved:event()},scripting:{executeScript:async options=>{calls.push(['script',options.func.name]);return [{result:read}];}}};
 return {api,page,calls,tabs,native,setPermission:v=>permission=v};
}
async function job(f){assert.equal(typeof mod.VideoJob,'function');const j=new mod.VideoJob(f.api,f.page,id,{pollMS:2,nativeTimeoutMS:50});j.done=j.run();return j;}
const until=async predicate=>{for(let i=0;i<100;i++){if(predicate())return;await new Promise(r=>setTimeout(r,2));}assert.fail('condition not reached');};
test('provider permissions are least privilege; rejects foreign job pages',()=>{
 assert.equal(typeof mod.providerOrigins,'function');assert.deepEqual(mod.providerOrigins(sourceURL),['https://www.youtube.com/*']);
 assert.deepEqual(mod.providerOrigins('https://www.bilibili.com/video/BV1BM411G7TU'),['https://www.bilibili.com/*','https://api.bilibili.com/*','https://*.hdslb.com/*']);
 assert.equal(mod.isJobPage({runtime:{id:'own',getURL:p=>`chrome-extension://own/${p}`}},{id:'evil',url:`chrome-extension://own/video-job.html#${id}`},id),false);
});
test('claim precedes permission setup; completion closes owned video then acknowledges',async()=>{
 const f=fake({permission:false}),j=await job(f);await until(()=>f.calls.some(x=>x[0]==='page'&&x[1].state==='permission'));
 assert.equal(f.tabs.has(9),false);f.setPermission(true);f.page.onMessage.emit({type:'permission',granted:true});await j.done;
 assert.equal(f.calls[0].operation,'claim');assert.ok(f.calls.some(x=>x.operation==='complete'));assert.ok(f.calls.findIndex(x=>x[0]==='remove'&&x[1]===9)<f.calls.findIndex(x=>x.operation==='closed'));
});
test('cancel before creation and during delayed creation cleans only owned tabs',async()=>{
 const first=fake({permission:false}),a=await job(first);await until(()=>first.calls.some(x=>x[0]==='page'));a.cancel();await a.done;assert.equal(first.tabs.has(9),false);assert.ok(first.calls.some(x=>x.operation==='closed'));
 let resolve;const f=fake({create:value=>new Promise(r=>resolve=()=>r({id:9,url:value.url}))}),j=await job(f);await until(()=>resolve);j.cancel();resolve();await j.done;assert.equal(f.tabs.has(9),false);
});
test('navigated owned video stops read and leaves unrelated page open',async()=>{
 const f=fake({read:{state:'pending'}}),j=await job(f);await until(()=>f.tabs.has(9));f.tabs.get(9).url='https://example.com/elsewhere';f.api.tabs.onUpdated.emit(9,{url:'https://example.com/elsewhere'},f.tabs.get(9));await j.done;
 assert.equal(f.tabs.has(9),true);assert.ok(f.calls.some(x=>x.operation==='fail'&&x.error==='chrome_navigation'));
});
test('native failure normalized and page/native disconnect cancel pending extraction',async()=>{
 const bad=fake({claimError:true});await (await job(bad)).done;assert.ok(bad.calls.some(x=>x[0]==='page'&&x[1].error==='chrome_failed'));
 for(const which of ['page','native']){const f=fake({read:{state:'pending'}}),j=await job(f);await until(()=>f.tabs.has(9));f[which].onDisconnect.emit();await j.done;assert.equal(f.tabs.has(9),false);}
});
test('permission denial is a terminal error without creating a video',async()=>{
 const f=fake({permission:false}),j=await job(f);await until(()=>f.calls.some(x=>x[0]==='page'));f.page.onMessage.emit({type:'permission',granted:false});await j.done;assert.ok(f.calls.some(x=>x.operation==='fail'&&x.error==='chrome_permission'));assert.equal(f.tabs.has(9),false);
});
test('cancel interrupts unresolved MAIN read and acknowledges promptly',async()=>{
 const f=fake();f.api.scripting.executeScript=options=>options.func.name==='readVideoPage'?new Promise(()=>{}):Promise.resolve([]);
 const j=await job(f);await until(()=>f.tabs.has(9));await new Promise(r=>setTimeout(r,2));j.cancel();
 const result=await Promise.race([j.done.then(()=>true),new Promise(r=>setTimeout(()=>r(false),100))]);assert.equal(result,true);assert.equal(f.tabs.has(9),false);assert.equal(f.tabs.has(8),false);
});
test('native operation mismatch fails the job without accepting a success',async()=>{
 const f=fake();f.native.postMessage=message=>queueMicrotask(()=>f.native.onMessage.emit({ok:true,operation:'wrong'}));
 const j=await job(f);await j.done;assert.ok(f.calls.some(x=>x[0]==='page'&&x[1].error==='chrome_failed'));assert.equal(f.tabs.has(9),false);
});
test('deadline and app cancellation stop pending reads and acknowledge cleanup',async()=>{
 for(const timeout of [false,true]){
  const f=fake({read:{state:'pending'}}),original=f.native.postMessage;
  f.native.postMessage=message=>{
   if(message.operation==='claim'&&timeout){f.calls.push(message);queueMicrotask(()=>f.native.onMessage.emit({ok:true,operation:'claim',request:{jobID:id,sourceURL,expiresAt:Date.now()/1000+0.02}}));}
   else if(message.operation==='status'&&!timeout){f.calls.push(message);queueMicrotask(()=>f.native.onMessage.emit({ok:true,operation:'status',cancelled:true}));}
   else original(message);
  };
  await (await job(f)).done;assert.equal(f.tabs.has(9),false);assert.ok(f.calls.some(x=>x.operation==='closed'));
  if(timeout)assert.ok(f.calls.some(x=>x.operation==='fail'&&x.error==='chrome_timeout'));
 }
});
test('new video pending navigation waits for its source document before extraction',async()=>{
 const f=fake({create:async value=>({id:9,url:'',pendingUrl:value.url})});const j=await job(f);
 await until(()=>f.tabs.has(9));await new Promise(r=>setTimeout(r,5));
 assert.equal(f.calls.some(x=>x[0]==='script'),false);
 f.tabs.set(9,{id:9,url:sourceURL});await j.done;assert.ok(f.calls.some(x=>x.operation==='complete'));
});
test('localized Bilibili job permissions accept selected part URL',()=>assert.equal(mod.providerOrigins('https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU?p=2')[0],'https://www.bilibili.com/*'));
test('English Bilibili job reads and cleans its owned locale-redirected tab',async()=>{
 const english='https://www.bilibili.com/en/video/BV1BM411G7TU?p=2';
 assert.equal(mod.providerOrigins(english)[0],'https://www.bilibili.com/*');
 const f=fake({create:async()=>({id:9,url:'https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU?p=2'}),read:{state:'success',duration:60,transcript:{sourceURL:english}}});
 const original=f.native.postMessage;
 f.native.postMessage=message=>{
  if(message.operation==='claim'){f.calls.push(message);queueMicrotask(()=>f.native.onMessage.emit({ok:true,operation:'claim',request:{jobID:id,sourceURL:english,expiresAt:Date.now()/1000+180}}));}
  else original(message);
 };
 await (await job(f)).done;assert.ok(f.calls.some(x=>x.operation==='complete'));
 assert.equal(f.tabs.has(9),false);assert.equal(f.tabs.has(8),false);
});
test('reader diagnostics are sanitized for final error page only and never native messages',async()=>{
 const f=fake({read:{state:'error',error:'chrome_no_captions',diagnostics:{stage:'caption',reason:'parse_error',captionStatus:200,captionBytes:0,text:'PRIVATE',sourceURL:'https://secret.invalid/'}}});
 await (await job(f)).done;
 const error=f.calls.find(x=>x[0]==='page'&&x[1].state==='error')[1];
 assert.deepEqual(error.diagnostics,{stage:'caption',reason:'parse_error',captionStatus:200,captionBytes:0});
 assert.equal(f.calls.some(x=>x.operation&&Object.hasOwn(x,'diagnostics')),false);
 assert.equal(f.tabs.has(9),false);
});
test('pending reader diagnostics survive deadline for final error details',async()=>{
 const f=fake({read:{state:'pending',reason:'preparing',diagnostics:{stage:'metadata',reason:'metadata_missing',metadata:0}}}),original=f.native.postMessage;
 f.native.postMessage=message=>{if(message.operation==='claim'){f.calls.push(message);queueMicrotask(()=>f.native.onMessage.emit({ok:true,operation:'claim',request:{jobID:id,sourceURL,expiresAt:Date.now()/1000+0.02}}));}else original(message);};
 await (await job(f)).done;
 assert.equal(f.calls.find(x=>x[0]==='page'&&x[1].state==='error')[1].diagnostics.reason,'metadata_missing');
});
