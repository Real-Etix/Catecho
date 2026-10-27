import test from 'node:test';
import assert from 'node:assert/strict';
const handlers = {}, calls = [];
globalThis.chrome = {
  runtime: {onConnect:{addListener:fn=>handlers.connect=fn}, onInstalled:{addListener: fn => handlers.installed=fn}, onMessage:{addListener:fn=>handlers.message=fn},
    sendNativeMessage: async (...args) => { calls.push(['native',...args]); return {ok:true}; }},
  contextMenus: {onClicked:{addListener:fn=>handlers.context=fn}, create: value=>calls.push(['menu',value]), removeAll: async()=>{}},
  commands: {onCommand:{addListener:fn=>handlers.command=fn}},
  tabs: {query: async()=>[{id:1, url:'https://example.com/a', title:'Fixture'}]},
  scripting: {executeScript: async()=>[{result:{schemaVersion:1,kind:'page',title:'Fixture',text:'Actual article.',sourceURL:'https://example.com/a'}}]},
  action: {setBadgeText: async value=>calls.push(['badge',value]), setTitle: async()=>{},setBadgeBackgroundColor:async()=>{}}
};
const {sendCapture} = await import('../worker.mjs');
test('loading worker never captures', ()=>assert.equal(calls.filter(x=>x[0]==='native').length,0));
test('explicit command captures and uses fixed native host', async()=>{
  await handlers.command('read-with-catecho');
  const invocation=calls.find(x=>x[0]==='native');
  assert.equal(invocation[1],'com.catecho.reader');
  assert.equal(invocation[2].text,'Actual article.');
});
test('selection context sends only selected text', async()=>{
  await handlers.context({menuItemId:'catecho-selection',selectionText:'Only this passage.',frameUrl:'https://example.com/frame'}, {id:1,url:'https://example.com/a',title:'Fixture'});
  assert.equal(calls.filter(x=>x[0]==='native').at(-1)[2].text,'Only this passage.');
});
test('native failures become visible errors', async()=>{
  chrome.runtime.sendNativeMessage=async()=>({ok:false,error:'Queue full'});
  await assert.rejects(sendCapture({schemaVersion:1,kind:'page',title:'Fixture',text:'Text',sourceURL:'https://example.com'}),/Queue full/);
});
