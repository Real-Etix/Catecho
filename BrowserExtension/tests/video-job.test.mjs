import test from 'node:test';
import assert from 'node:assert/strict';
import {mountVideoJobPage} from '../video-job.mjs';
function fixture(){
 const elements=Object.fromEntries(['status','source','enable','cancel','details','diagnostics'].map(name=>[name,{textContent:'',hidden:name==='enable',disabled:false,removeAttribute(name){delete this[name];},addEventListener(type,handler){this[type]=handler;}}]));
 let receive,disconnected,requested=0,connected=0;const sent=[];
 const port={onMessage:{addListener:f=>receive=f},onDisconnect:{addListener:f=>disconnected=f},postMessage:m=>sent.push(m)};
 mountVideoJobPage({runtime:{connect:()=>{connected++;return port;}},permissions:{request:async()=>{requested++;return true;}}},{querySelector:id=>elements[id.slice(1)]});
 return {elements,sent,receive:message=>receive(message),disconnect:()=>disconnected(),requested:()=>requested,connected:()=>connected};
}
test('permission is requested only by the enable gesture and failure remains terminal',async()=>{
 const f=fixture();f.receive({state:'permission',sourceURL:'https://www.youtube.com/watch?v=XSfmOH_xVSU',origins:['https://www.youtube.com/*']});
 assert.equal(f.elements.source.href,'https://www.youtube.com/watch?v=XSfmOH_xVSU');assert.equal(f.requested(),0);assert.equal(f.elements.enable.hidden,false);await f.elements.enable.click();assert.equal(f.requested(),1);assert.deepEqual(f.sent,[{type:'permission',granted:true}]);
 f.receive({state:'error',error:'chrome_no_captions'});const text=f.elements.status.textContent;f.receive({state:'closed',success:false});f.disconnect();assert.equal(f.elements.status.textContent,text);assert.equal(f.connected(),1);
});
test('verification guidance and cancel action are explicit and connection failure visible',()=>{
 const f=fixture();f.receive({state:'preparing',reason:'chrome_verification'});assert.match(f.elements.status.textContent,/human verification/);f.elements.cancel.click();assert.deepEqual(f.sent,[{type:'cancel'}]);f.disconnect();assert.match(f.elements.status.textContent,/could not connect/);
});

test('Read details renders only fixed bounded diagnostic fields as plain text on error',()=>{
 const f=fixture();
 f.receive({state:'error',error:'chrome_no_captions',diagnostics:{stage:'caption',reason:'parse_error',captionStatus:403,captionBytes:999999999,text:'<img src=x onerror=alert(1)>',sourceURL:'https://secret.invalid',metadata:1}});
 assert.equal(f.elements.details.hidden,false);
 const text=f.elements.diagnostics.textContent;
 assert.match(text,/captionStatus: 403/);assert.match(text,/captionBytes: 1048577/);assert.doesNotMatch(text,/img|secret|sourceURL/);assert.ok(text.length<512);
 f.receive({state:'closed',success:false});f.disconnect();assert.equal(f.elements.diagnostics.textContent,text);
 const empty=fixture();empty.receive({state:'error',diagnostics:{text:'private'}});assert.equal(empty.elements.details.hidden,true);
});
