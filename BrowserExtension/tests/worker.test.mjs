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
test('blank or missing Read selection never injects or sends a page', async t => {
  const script = t.mock.method(chrome.scripting, 'executeScript');
  const native = t.mock.method(chrome.runtime, 'sendNativeMessage');
  for (const selectionText of [undefined, '', ' \t\n']) {
    const response = await handlers.context({menuItemId:'catecho-selection',selectionText}, {id:1,url:'https://example.com/a'});
    assert.equal(script.mock.callCount(),0);
    assert.equal(native.mock.callCount(),0);
    assert.equal(response.ok,false);
    assert.match(response.error,/select/i);
  }
});
test('native failures become visible errors', async()=>{
  chrome.runtime.sendNativeMessage=async()=>({ok:false,error:'Queue full'});
  await assert.rejects(sendCapture({schemaVersion:1,kind:'page',title:'Fixture',text:'Text',sourceURL:'https://example.com'}),/Queue full/);
});

test('translation menu is selection-only on HTTP(S) documents', async()=>{
  calls.length=0;
  await handlers.installed();
  assert.deepEqual(calls.find(x=>x[0]==='menu' && x[1].id==='catecho-translate-selection')?.[1], {
    id:'catecho-translate-selection',title:'Translate & Explain with Catecho',contexts:['selection'],documentUrlPatterns:['http://*/*','https://*/*']
  });
  assert.equal(calls.filter(x=>x[0]==='menu').length,3);
});
test('translation sends exact event selection without scripting or page fallback', async()=>{
  calls.length=0;
  chrome.scripting.executeScript=async()=>{calls.push(['script']);throw new Error('Translation must never inject');};
  chrome.runtime.sendNativeMessage=async(...args)=>{calls.push(['native',...args]);return {ok:true};};
  const text='  if (x) {\r\n    return x;\r}\n\n';
  await handlers.context({menuItemId:'catecho-translate-selection',selectionText:text,frameUrl:'https://example.com/frame'}, {id:1,url:'https://example.com/a',title:'Fixture'});
  assert.deepEqual(calls.find(x=>x[0]==='native'),['native','com.catecho.reader',{
    type:'translation-request',schemaVersion:1,selection:{kind:'selection',title:'Fixture',text:text.replace(/\r\n?/g,'\n'),sourceURL:'https://example.com/frame'}
  }]);
});
test('translation URL chooses usable frame then tab and never invents title', async()=>{
  for (const frameUrl of ['chrome-extension://private/page','file:///private/test','https://user:secret@example.com','https://bad.example/\t','https://example.com/'+ 'x'.repeat(4096),'https:example.com','https:///example.com','https://example.com\\private']) {
    calls.length=0;
    await handlers.context({menuItemId:'catecho-translate-selection',selectionText:'Text',frameUrl}, {id:1,url:'https://example.com/a'});
    const selection=calls.find(x=>x[0]==='native')?.[2].selection;
    assert.equal(selection?.sourceURL,'https://example.com/a');
    assert.equal(selection.title,'');
  }
  calls.length=0;
  await handlers.context({menuItemId:'catecho-translate-selection',selectionText:'Text',frameUrl:'HTTPS://example.com/frame'}, {id:1,url:'chrome://settings'});
  assert.equal(calls.find(x=>x[0]==='native')?.[2].selection.sourceURL,'HTTPS://example.com/frame');
});
test('missing, oversized, NUL and invalid metadata translation fail visibly without sending', async()=>{
  chrome.action.setTitle=async value=>calls.push(['title',value]);
  for (const [selectionText,title,url] of [[undefined,'Fixture','https://example.com'],[' \n','Fixture','https://example.com'],['中'.repeat(4001),'Fixture','https://example.com'],['x\0','Fixture','https://example.com'],['x','中'.repeat(171),'https://example.com'],['x','Title','file:///tmp/private']]) {
    calls.length=0;
    await handlers.context({menuItemId:'catecho-translate-selection',selectionText}, {id:1,url,title});
    assert.equal(calls.filter(x=>x[0]==='native').length,0);
    assert.equal(calls.filter(x=>x[0]==='script').length,0);
    assert.ok(calls.some(x=>x[0]==='badge' && x[1].text==='!'));
  }
  assert.ok(calls.some(x=>x[0]==='title' && x[1].title));
});
test('translation accepts inclusive raw byte limit and reports native host failure', async()=>{
  calls.length=0;
  chrome.runtime.sendNativeMessage=async(...args)=>{calls.push(['native',...args]);return {ok:true};};
  await handlers.context({menuItemId:'catecho-translate-selection',selectionText:'中'.repeat(4000)}, {id:1,url:'https://example.com',title:'Fixture'});
  assert.equal(calls.filter(x=>x[0]==='native').length,1);
  calls.length=0;
  chrome.runtime.sendNativeMessage=async()=>{throw new Error('Disconnected');};
  await handlers.context({menuItemId:'catecho-translate-selection',selectionText:'Text'}, {id:1,url:'https://example.com',title:'Fixture'});
  assert.ok(calls.some(x=>x[0]==='badge' && x[1].text==='!'));
  assert.match(calls.find(x=>x[0]==='title')[1].title,/not connected/);
  calls.length=0;
  chrome.runtime.sendNativeMessage=async()=>({ok:false,error:'Queue full'});
  await handlers.context({menuItemId:'catecho-translate-selection',selectionText:'Text'}, {id:1,url:'https://example.com',title:'Fixture'});
  assert.equal(calls.find(x=>x[0]==='title')[1].title,'Queue full');
});
