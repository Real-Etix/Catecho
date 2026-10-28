import test from 'node:test';
import assert from 'node:assert/strict';
const module = await import('../video-reader.mjs').catch(()=>({}));
const yt='https://www.youtube.com/watch?v=XSfmOH_xVSU';
const player=(overrides={})=>({videoDetails:{videoId:'XSfmOH_xVSU',lengthSeconds:'4712',title:'讲座'},...overrides});
const captions={events:[{tStartMs:1000,dDurationMs:2000,segs:[{utf8:'你好 '},{utf8:'世界'}]}]};
async function parse(snapshot,sourceURL=yt){assert.equal(typeof module.readVideoPage,'function');return module.readVideoPage({sourceURL,snapshot});}
test('matching YouTube JSON3 preserves Chinese and verified full duration',async()=>{
 const result=await parse({player:player(),captionData:captions}); assert.equal(result.state,'success'); assert.equal(result.duration,4712); assert.equal(result.transcript.segments[0].text,'你好 世界'); assert.equal(result.transcript.method,'captions');
});
test('YouTube mismatched player, missing and excess full duration fail',async()=>{
 for(const details of [{videoId:'other',lengthSeconds:'40'},{videoId:'XSfmOH_xVSU'},{videoId:'XSfmOH_xVSU',lengthSeconds:'7201'}]) assert.equal((await parse({player:player({videoDetails:details}),captionData:captions})).state,'error');
});
test('full native transcript data accepted; any continuation or visible rows alone rejected',async()=>{
 const segment={transcriptSegmentRenderer:{startMs:'1000',endMs:'3000',snippet:{runs:[{text:'完整字幕'}]}}};
 const snapshot={player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments:[segment]}}};
 assert.equal((await parse(snapshot)).state,'success');
 snapshot.transcriptData.transcriptSegmentListRenderer.initialSegments.push({continuationItemRenderer:{}});
 assert.equal((await parse(snapshot)).error,'chrome_no_captions');
 assert.equal((await parse({player:player(),visibleRows:['partial']})).error,'chrome_no_captions');
});
test('complete initialSegments extract only supported YouTube snippet text forms',async()=>{
 const snippets=[
  [{simpleText:'English captions'},'English captions'],
  [{simpleText:'中文字幕'},'中文字幕'],
  ['String snippet','String snippet'],
  [{text:'Plain text wrapper'},'Plain text wrapper'],
  [{content:'Legacy content'},'Legacy content'],
  [{runs:[{text:'Legacy '},{text:'runs'}]},'Legacy runs']
 ];
 const initialSegments=snippets.map(([snippet],index)=>({transcriptSegmentRenderer:{startMs:String(index*1000),endMs:String((index+1)*1000),snippet}}));
 const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments}}});
 assert.equal(result.state,'success');
 assert.deepEqual(result.transcript.segments.map(segment=>segment.text),snippets.map(([,text])=>text));
});
const legacyCue=(startMs,endMs,snippet={})=>({transcriptSegmentRenderer:{startMs,endMs,snippet}});
const transcriptSnapshot=initialSegments=>({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments}}});
const chapter=(startMs=0,endMs=4712000)=>({transcriptSectionHeaderRenderer:{startMs,endMs}});
test('complete legacy transcript skips a chapter header between spoken cues',async()=>{
 const result=await parse(transcriptSnapshot([
  {transcriptSegmentRenderer:{startMs:'1000',endMs:'3000',snippet:'First spoken cue'}},
  {transcriptSectionHeaderRenderer:{startMs:'2000',endMs:'4000'}},
  {transcriptSegmentRenderer:{startMs:'3000',endMs:'5000',snippet:'第二段字幕'}}
 ]));
 assert.equal(result.state,'success');
 assert.deepEqual(result.transcript.segments,[{start:1,end:3,text:'First spoken cue'},{start:3,end:5,text:'第二段字幕'}]);
});
test('serialized reader skips first middle and final chapter metadata and preserves full caption provenance',async()=>{
 const snapshot=transcriptSnapshot([
  chapter(' 0 ','4712000'),
  legacyCue('1000','3500',{runs:[{text:'First '},{text:'spoken cue'}]}),
  {transcriptSectionHeaderRenderer:{startMs:3000,endMs:4500,title:'Never spoken',snippet:'Never a caption',accessibility:{label:'Chapter label'},trackingParams:'Metadata'}},
  legacyCue('2000','4500',{simpleText:'第二段字幕'}),
  chapter(0,1000)
 ]);
 const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)();
 const result=await isolatedReader({sourceURL:yt,snapshot});
 assert.equal(result.state,'success');assert.equal(result.duration,4712);
 assert.deepEqual(result.transcript,{schemaVersion:1,sourceURL:yt,title:'讲座',method:'captions',segments:[
  {start:1,end:3.5,text:'First spoken cue'},{start:2,end:4.5,text:'第二段字幕'}
 ]});
});
test('chapter-only lists and lists containing only chapters and valid blank cues fail',async()=>{
 for(const initialSegments of [[chapter()],[chapter(),chapter(1000,2000)],[chapter(),legacyCue(0,1000)]]){
  const result=await parse(transcriptSnapshot(initialSegments));
  assert.equal(result.state,'error');assert.equal(result.error,'chrome_no_captions');
 }
});
test('serialized reader permits a chapter end exactly one second past verified duration',async()=>{
 const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)();
 for(const header of [chapter(4712000,4713000),chapter('4712000','4713000')]){
  const result=await isolatedReader({sourceURL:yt,snapshot:transcriptSnapshot([legacyCue(1000,2000,'Spoken'),header])});
  assert.equal(result.state,'success');assert.equal(result.duration,4712);
  assert.deepEqual(result.transcript,{schemaVersion:1,sourceURL:yt,title:'讲座',method:'captions',segments:[{start:1,end:2,text:'Spoken'}]});
 }
});
test('chapter rounding allowance rejects ends beyond one second and starts past duration',async()=>{
 for(const header of [chapter(0,4713001),chapter(4712001,4713000)]){
  const result=await parse(transcriptSnapshot([legacyCue(1000,2000,'Spoken'),header]));
  assert.equal(result.state,'error');assert.equal(result.diagnostics.reason,'transcript_partial');
 }
});
test('chapter rounding allowance preserves the absolute two-hour cap and player duration bound',async()=>{
 const snapshot=transcriptSnapshot([legacyCue(1000,2000,'Spoken'),chapter(0,7200000)]);
 snapshot.player=player({videoDetails:{videoId:'XSfmOH_xVSU',lengthSeconds:'7200',title:'讲座'}});
 assert.equal((await parse(snapshot)).state,'success');
 snapshot.transcriptData.transcriptSegmentListRenderer.initialSegments[1]=chapter(0,7200001);
 assert.equal((await parse(snapshot)).diagnostics.reason,'transcript_partial');
 snapshot.player.videoDetails.lengthSeconds='7201';
 assert.equal((await parse(snapshot)).diagnostics.reason,'duration_invalid');
});
test('rounded chapter metadata never extends spoken cue bounds',async()=>{
 for(const cue of [legacyCue(1000,4712001,'Past verified duration'),legacyCue(1000,4712001)]){
  const result=await parse(transcriptSnapshot([legacyCue(0,1000,'Spoken'),cue,chapter(0,4713000)]));
  assert.equal(result.state,'error');assert.equal(result.diagnostics.reason,'end_over_duration');
 }
});
test('chapter bounds reject missing coerced nonfinite negative reversed and over-duration values',async()=>{
 const malformed=[...['startMs','endMs'].flatMap(key=>[undefined,null,true,false,'',' ',NaN,Infinity,'NaN','Infinity','bad',{},[]].map(value=>({...chapter().transcriptSectionHeaderRenderer,[key]:value}))),
  {endMs:1000},{startMs:0},{startMs:-1,endMs:1000},{startMs:-Number.MIN_VALUE,endMs:1000},{startMs:1000,endMs:1000},{startMs:1000,endMs:500},{startMs:0,endMs:4713001}];
 for(const renderer of malformed){
  const result=await parse(transcriptSnapshot([legacyCue(0,1000,'Spoken'),{transcriptSectionHeaderRenderer:renderer}]));
  assert.equal(result.state,'error');assert.equal(result.error,'chrome_no_captions');
 }
});
test('chapter recognition requires exclusive plain-object entries and renderers',async()=>{
 const inherited=Object.assign(Object.create({unknown:true}),chapter());
 const arrayEntry=Object.assign([],chapter());
 const hidden=Object.defineProperty(chapter(),'unknown',{value:{}});
 const symbol={...chapter(),[Symbol('unknown')]:{}};
 const classRenderer=Object.assign(new(class Chapter {})(),chapter().transcriptSectionHeaderRenderer);
 for(const item of [null,undefined,{},[],42,'chapter',inherited,arrayEntry,hidden,symbol,
  {...chapter(),unknownRenderer:{}},{...chapter(),continuationItemRenderer:{}},
  ...[null,undefined,[],42,'chapter',new Date(0),classRenderer,Object.create({startMs:0,endMs:1000})].map(renderer=>({transcriptSectionHeaderRenderer:renderer}))]){
  const result=await parse(transcriptSnapshot([legacyCue(0,1000,'Spoken'),item]));
  assert.equal(result.state,'error');assert.equal(result.error,'chrome_no_captions');
 }
});
test('chapters cannot hide continuations malformed speech tails or spoken ordering failures',async()=>{
 const snapshot=transcriptSnapshot([chapter(),legacyCue(0,1000,'Spoken'),chapter(1000,2000)]);
 snapshot.transcriptData.transcriptSegmentListRenderer.continuations=[{}];
 assert.equal((await parse(snapshot)).diagnostics.reason,'transcript_partial');
 for(const tail of [{continuationItemRenderer:{}},{unknownRenderer:{}},legacyCue(1000,2000,{runs:[{text:'Before'},{text:42}]}),legacyCue(1000,4712001,'Over duration')]){
  const result=await parse(transcriptSnapshot([chapter(),legacyCue(0,1000,'Spoken'),chapter(1000,2000),tail]));
  assert.equal(result.state,'error');assert.equal(result.error,'chrome_no_captions');
 }
 const unordered=await parse(transcriptSnapshot([chapter(),legacyCue(2000,3000,'First'),chapter(0,1000),legacyCue(1000,2000,'Out of order')]));
 assert.equal(unordered.diagnostics.reason,'start_out_of_order');
 const blank=await parse(transcriptSnapshot([chapter(),legacyCue(0,4712001),legacyCue(1000,2000,'Spoken')]));
 assert.equal(blank.diagnostics.reason,'end_over_duration');
});
test('chapter filtering cannot hide sparse raw list entries',async()=>{
 const initialSegments=[chapter(),legacyCue(0,1000,'Spoken'),,chapter(1000,2000)];
 const result=await parse(transcriptSnapshot(initialSegments));
 assert.equal(result.state,'error');assert.equal(result.error,'chrome_no_captions');
});
test('spoken renderers retain precedence over accompanying chapter markers',async()=>{
 for(const header of [chapter().transcriptSectionHeaderRenderer,null,{startMs:-1,endMs:'bad'}]){
  const initialSegments=[
   {...legacyCue(0,1000,'Legacy spoken'),transcriptSegmentViewModel:{startMs:0,endMs:1000,simpleText:'Do not choose'},transcriptSectionHeaderRenderer:header},
   {transcriptSegmentViewModel:{startMs:1000,endMs:2000,simpleText:'View-model spoken'},transcriptSectionHeaderRenderer:header}
  ];
  const result=await parse(transcriptSnapshot(initialSegments));
  assert.deepEqual(result.transcript?.segments,[{start:0,end:1,text:'Legacy spoken'},{start:1,end:2,text:'View-model spoken'}]);
  initialSegments.push({...legacyCue(2000,3000,{runs:[{text:42}]}),...chapter()});
  assert.equal((await parse(transcriptSnapshot(initialSegments))).diagnostics.reason,'text_empty');
 }
});
test('chapters retain the raw twenty-thousand item count before filtering',async()=>{
 const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','__catechoVideoReads'].map(key=>[key,globalThis[key]]));
 const initialSegments=[...Array.from({length:19999},()=>chapter(0,1000)),legacyCue(1000,2000,'Spoken')];
 try{
  globalThis.location={href:yt};globalThis.ytInitialPlayerResponse=player({captions:{}});
  globalThis.document={querySelector:()=>null,querySelectorAll:selector=>selector==='ytd-transcript-renderer'?[{data:{transcriptSegmentListRenderer:{initialSegments}}}]:[]};
  globalThis.__catechoVideoReads=new Map();
  const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)(),request={sourceURL:yt,token:'chapter-raw-limit-fixture'};
  const result=await isolatedReader(request);
  assert.equal(result.state,'success');assert.deepEqual(result.transcript.segments,[{start:1,end:2,text:'Spoken'}]);
  initialSegments.push(chapter(1000,2000));
  globalThis.__catechoVideoReads.get(request.token).started-=15001;
  const excess=await isolatedReader(request);
  assert.equal(excess.state,'error');assert.equal(excess.diagnostics.reason,'transcript_partial');assert.equal(excess.diagnostics.segments,20001);
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
});
test('complete legacy transcript removes an explicitly blank opening cue after validating it',async()=>{
 const snapshot=transcriptSnapshot([
  legacyCue('0','5270'),legacyCue('5270','7000',{runs:[{text:'English cue'}]}),
  legacyCue('7000','9000',{simpleText:'中文字幕'})
 ]);
 // MAIN-world serialization must retain every dependency used by this compatibility path.
 const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)();
 const result=await isolatedReader({sourceURL:yt,snapshot});
 assert.equal(result.state,'success');
 assert.deepEqual(result.transcript,{schemaVersion:1,sourceURL:yt,title:'讲座',method:'captions',segments:[
  {start:5.27,end:7,text:'English cue'},{start:7,end:9,text:'中文字幕'}
 ]});
 assert.equal(result.duration,4712);
});
test('complete legacy transcript validates then removes middle and final blank cues',async()=>{
 const result=await parse(transcriptSnapshot([
  legacyCue(0,1000,'First'),legacyCue(1000,2000),legacyCue(2000,3000,'第二句'),legacyCue(3000,4000)
 ]));
 assert.equal(result.state,'success');
 assert.deepEqual(result.transcript.segments,[{start:0,end:1,text:'First'},{start:2,end:3,text:'第二句'}]);
});
test('a complete transcript with only explicit blank cues still fails',async()=>{
 const result=await parse(transcriptSnapshot([legacyCue(0,1000),legacyCue(1000,2000)]));
 assert.equal(result.state,'error');assert.equal(result.error,'chrome_no_captions');
});
test('explicit blank legacy cues retain all timing checks before removal',async()=>{
 for(const [reason,start,end]of [
  ['start_negative',-1,1000],['start_nonfinite','NaN',1000],['end_nonfinite',0,'Infinity'],
  ['end_not_after_start',1000,1000],['end_not_after_start',1000,500],
  ['end_over_duration',0,4712001],['start_out_of_order',500,2000]
 ]){
  const initialSegments=reason==='start_out_of_order'?[legacyCue(1000,1500,'First'),legacyCue(start,end)]:[legacyCue(start,end),legacyCue(3000,4000,'Readable')];
  const result=await parse(transcriptSnapshot(initialSegments));
  assert.equal(result.state,'error',reason);assert.equal(result.diagnostics.reason,reason);
  assert.equal(result.diagnostics.validationIndex,reason==='start_out_of_order'?1:0);
 }
 // The next readable cue must also remain ordered after a valid blank cue.
 const result=await parse(transcriptSnapshot([legacyCue(2000,3000),legacyCue(1000,2000,'Out of order')]));
 assert.equal(result.diagnostics.reason,'start_out_of_order');assert.equal(result.diagnostics.validationIndex,1);
});
test('blank cue compatibility never accepts malformed or unknown empty text shapes',async()=>{
 const withSymbol={[Symbol('unknown')]:true},withHidden=Object.defineProperty({},'unknown',{value:true});
 for(const snippet of [undefined,null,[],new Date(0),new(class Empty {})(),Object.create({unknown:true}),withSymbol,withHidden,
  '', ' ', 0, false, {unknown:true},{simpleText:''},{content:[]},{runs:[]},{runs:[{text:''}]},
  {runs:[{text:'before'},{text:7},{text:'after'}]}]){
  const malformed=legacyCue(0,1000);malformed.transcriptSegmentRenderer.snippet=snippet;
  const result=await parse(transcriptSnapshot([malformed,legacyCue(1000,2000,'Readable')]));
  assert.equal(result.state,'error');assert.equal(result.diagnostics.reason,'text_empty');
 }
 const missing=legacyCue(0,1000);delete missing.transcriptSegmentRenderer.snippet;
 assert.equal((await parse(transcriptSnapshot([missing,legacyCue(1000,2000,'Readable')]))).state,'error');
 for(const item of [{snippet:{}},{simpleText:'',snippet:{}}]){
  const result=await parse(transcriptSnapshot([{transcriptSegmentViewModel:{startMs:0,endMs:1000,...item}},legacyCue(1000,2000,'Readable')]));
  assert.equal(result.state,'error');assert.equal(result.diagnostics.reason,'text_empty');
 }
});
test('blank cues cannot make partial, overlong or oversized transcript data acceptable',async()=>{
 const snapshot=transcriptSnapshot([legacyCue(0,1000),legacyCue(1000,2000,'Readable')]);
 snapshot.transcriptData.transcriptSegmentListRenderer.continuations=[{}];
 assert.equal((await parse(snapshot)).diagnostics.reason,'transcript_partial');
 snapshot.transcriptData.transcriptSegmentListRenderer.continuations=[];
 snapshot.player=player({videoDetails:{videoId:'XSfmOH_xVSU',lengthSeconds:'7201',title:'Synthetic'}});
 assert.equal((await parse(snapshot)).diagnostics.reason,'duration_invalid');
 snapshot.player=player();snapshot.transcriptData.transcriptSegmentListRenderer.initialSegments[1]=legacyCue(1000,2000,'X'.repeat(80001));
 assert.equal((await parse(snapshot)).diagnostics.reason,'text_limit');
 snapshot.padding='X'.repeat(1048576);
 assert.equal((await parse(snapshot)).diagnostics.reason,'response_limit');
});
test('blank legacy cues count toward the raw twenty-thousand segment limit',async()=>{
 const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','__catechoVideoReads'].map(key=>[key,globalThis[key]]));
 const initialSegments=[...Array.from({length:19999},()=>legacyCue(0,1000)),legacyCue(1000,2000,'Readable')];
 try{
  globalThis.location={href:yt};globalThis.ytInitialPlayerResponse=player({captions:{}});
  globalThis.document={querySelector:()=>null,querySelectorAll:selector=>selector==='ytd-transcript-renderer'?[{data:{transcriptSegmentListRenderer:{initialSegments}}}]:[]};
  globalThis.__catechoVideoReads=new Map();
  const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)(),request={sourceURL:yt,token:'raw-limit-fixture'};
  const result=await isolatedReader(request);
  assert.equal(result.state,'success');assert.deepEqual(result.transcript.segments,[{start:1,end:2,text:'Readable'}]);
  initialSegments.push(legacyCue(2000,3000));
  globalThis.__catechoVideoReads.get(request.token).started-=15001;
  const excess=await isolatedReader(request);
  assert.equal(excess.state,'error');assert.equal(excess.diagnostics.reason,'transcript_partial');
  assert.equal(excess.diagnostics.segments,20001);
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
});
test('object-valued caption text is rejected without coercion',async()=>{
 const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentRenderer:{startMs:'0',endMs:'1000',snippet:{simpleText:{text:'must not stringify'}}}}]}}});
 assert.equal(result.error,'chrome_no_captions');
});
test('runs with any non-string text reject the whole cue without dropping content',async()=>{
 for(const badRun of [{text:{value:'middle'}},{text:null},{text:7},null]){
  const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentRenderer:{startMs:'0',endMs:'1000',snippet:{runs:[{text:'before '},badRun,{text:'after'}]}}}]}}});
  assert.equal(result.error,'chrome_no_captions');
 }
});
test('no caption and excessive transcript bytes fail honestly',async()=>{
 assert.equal((await parse({player:player()})).error,'chrome_no_captions');
 assert.equal((await parse({player:player(),captionData:{events:[{tStartMs:0,dDurationMs:1000,segs:[{utf8:'中'.repeat(30000)}]}]}})).state,'error');
});
test('Bilibili selected multipart binds BVID CID part and duration',async()=>{
 const source='https://www.bilibili.com/video/BV1BM411G7TU?p=2';
 const initialState={bvid:'BV1BM411G7TU',p:2,videoData:{bvid:'BV1BM411G7TU',title:'分集',pages:[{page:1,cid:11,duration:100},{page:2,cid:22,duration:600}]}};
 const snapshot={initialState,subtitleMetadata:{bvid:'BV1BM411G7TU',cid:22},captionData:{body:[{from:1,to:2,content:'中文字幕'}]}};
 assert.equal((await parse(snapshot,source)).duration,600);
 snapshot.subtitleMetadata.cid=11; assert.equal((await parse(snapshot,source)).state,'error');
 snapshot.subtitleMetadata.cid=22; initialState.p=1; assert.equal((await parse(snapshot,source)).error,'chrome_navigation');
});
test('location and segment time bounds are verified',async()=>{
 assert.equal((await parse({player:player(),locationURL:'https://www.youtube.com/watch?v=aaaaaaaaaaa',captionData:captions})).error,'chrome_navigation');
 assert.equal((await parse({player:player(),captionData:{events:[{tStartMs:4712000,dDurationMs:2000,segs:[{utf8:'outside'}]}]}})).state,'error');
});
test('new full transcript view-model list is accepted without relying on visible DOM rows',async()=>{
 const transcriptData={transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentViewModel:{startMs:'1000',endMs:'2000',snippet:{content:'新版完整字幕'}}}]}};
 assert.equal((await parse({player:player(),transcriptData})).transcript?.segments[0]?.text,'新版完整字幕');
});
test('view-model direct simpleText accepts synthetic English and Chinese cues with timings',async()=>{
 const initialSegments=[
  {transcriptSegmentViewModel:{startMs:'1000',endMs:'2000',simpleText:'English cue'}},
  {transcriptSegmentViewModel:{startMs:'2000',endMs:'3500',simpleText:'中文字幕'}}
 ];
 const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments}}});
 assert.equal(result.state,'success');
 assert.deepEqual(result.transcript.segments.map(({start,end,text})=>({start,end,text})),[
  {start:1,end:2,text:'English cue'},{start:2,end:3.5,text:'中文字幕'}
 ]);
});
test('malformed or empty direct view-model simpleText rejects the full list',async()=>{
 for(const simpleText of [null,{},'']){
  const initialSegments=[
   {transcriptSegmentViewModel:{startMs:'0',endMs:'1000',simpleText,snippet:{content:'must not fall back'}}}
  ];
  assert.equal((await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments}}})).error,'chrome_no_captions');
 }
});
test('renderer ignores unsupported top-level simpleText and still parses snippet',async()=>{
 const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments:[
  {transcriptSegmentRenderer:{startMs:'0',endMs:'1000',simpleText:'unsupported',snippet:{content:'legacy renderer cue'}}}
 ]}}});
 assert.equal(result.transcript?.segments[0]?.text,'legacy renderer cue');
});
test('renderer wins dual-property entries and ignores valid or malformed renderer simpleText',async()=>{
 for(const simpleText of ['unsupported renderer value',{}]){
  const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments:[
   {transcriptSegmentRenderer:{startMs:'0',endMs:'1000',simpleText,snippet:{content:'renderer snippet'}},transcriptSegmentViewModel:{startMs:'0',endMs:'1000',simpleText:'view-model text'}}
  ]}}});
  assert.equal(result.transcript?.segments[0]?.text,'renderer snippet');
 }
});
test('YouTube watch-page recovery runs once across repeated polls without player metadata',async()=>{
 const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','fetch','__catechoVideoReads'].map(key=>[key,globalThis[key]]));
 const calls=[];
 try{
  globalThis.location={href:yt};
  globalThis.document={querySelectorAll:()=>[],querySelector:()=>null};
  delete globalThis.ytInitialPlayerResponse;
  delete globalThis.__catechoVideoReads;
  globalThis.fetch=async url=>{calls.push(url);return new Response('<html>No player metadata yet</html>');};
  const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)();
  for(let poll=0;poll<3;poll++)assert.equal((await isolatedReader({sourceURL:yt,token:'missing-metadata-fixture'})).reason,'preparing');
  assert.deepEqual(calls,[yt]);
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
});
test('matching recovered YouTube metadata survives until complete UI transcript arrives',async()=>{
 const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','fetch','__catechoVideoReads'].map(key=>[key,globalThis[key]]));
 try{
  for(const exposed of [undefined,player({videoDetails:{videoId:'XSfmOH_xVSU',lengthSeconds:'1',title:'Altered metadata'}})]){
   const calls=[];let transcriptData;
   globalThis.location={href:yt};
   globalThis.document={querySelectorAll:selector=>selector==='ytd-transcript-renderer'?[{data:transcriptData}]:[],querySelector:()=>null};
   globalThis.ytInitialPlayerResponse=exposed;
   delete globalThis.__catechoVideoReads;
   globalThis.fetch=async url=>{calls.push(url);return new Response(`var ytInitialPlayerResponse = ${JSON.stringify(player())};`);};
   const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)();
   const request={sourceURL:yt,token:'recovered-metadata-fixture'};
   assert.equal((await isolatedReader(request)).reason,'preparing');
   transcriptData={transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentRenderer:{startMs:'1000',endMs:'3000',snippet:{runs:[{text:'延迟完整字幕'}]}}}]}};
   const result=await isolatedReader(request);
   assert.equal(result.state,'success');
   assert.equal(result.duration,4712);
   assert.equal(result.transcript.title,'讲座');
   assert.equal(result.transcript.sourceURL,yt);
   assert.deepEqual(result.transcript.segments,[{start:1,end:3,text:'延迟完整字幕'}]);
   assert.deepEqual(calls,[yt]);
   globalThis.location.href='https://www.youtube.com/watch?v=aaaaaaaaaaa';
   assert.equal((await isolatedReader(request)).error,'chrome_navigation');
  }
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
});
test('wrong-ID YouTube watch recovery is never reused for a later UI transcript',async()=>{
 const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','fetch','__catechoVideoReads'].map(key=>[key,globalThis[key]]));
 const calls=[];let transcriptData;
 try{
  globalThis.location={href:yt};
  globalThis.document={querySelectorAll:selector=>selector==='ytd-transcript-renderer'?[{data:transcriptData}]:[],querySelector:()=>null};
  delete globalThis.ytInitialPlayerResponse;
  delete globalThis.__catechoVideoReads;
  globalThis.fetch=async url=>{calls.push(url);return new Response(`var ytInitialPlayerResponse = ${JSON.stringify(player({videoDetails:{videoId:'aaaaaaaaaaa',lengthSeconds:'4712',title:'Wrong video'}}))};`);};
  const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)();
  const request={sourceURL:yt,token:'wrong-recovered-metadata-fixture'};
  assert.equal((await isolatedReader(request)).reason,'preparing');
  transcriptData={transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentRenderer:{startMs:'1000',endMs:'3000',snippet:{runs:[{text:'不能误用的字幕'}]}}}]}};
  assert.equal((await isolatedReader(request)).reason,'preparing');
  assert.deepEqual(calls,[yt]);
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
});
test('malformed YouTube caption JSON falls back to complete initialSegments and rejects partial data',async()=>{
 const transcriptData={transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentRenderer:{startMs:'1000',endMs:'3000',snippet:{runs:[{text:'完整备用字幕'}]}}}]}};
 const snapshot={player:player(),captionData:'{malformed JSON',transcriptData};
 const result=await parse(snapshot);
 assert.equal(result.state,'success');
 assert.deepEqual(result.transcript.segments,[{start:1,end:3,text:'完整备用字幕'}]);
 transcriptData.transcriptSegmentListRenderer.continuations=[{nextContinuationData:{}}];
 assert.equal((await parse(snapshot)).error,'chrome_no_captions');
 delete snapshot.transcriptData;
 assert.equal((await parse(snapshot)).error,'chrome_no_captions');
});
test('Bilibili uses browser session for metadata and omits credentials on public subtitle CDN',async()=>{
 const saved=Object.fromEntries(['location','document','__INITIAL_STATE__','fetch'].map(key=>[key,globalThis[key]])),calls=[];
 try{
  globalThis.location={href:'https://www.bilibili.com/video/BV1BM411G7TU?p=2'};
  globalThis.document={querySelectorAll:()=>[]};
  globalThis.__INITIAL_STATE__={bvid:'BV1BM411G7TU',p:2,videoData:{bvid:'BV1BM411G7TU',title:'CDN fixture',pages:[{page:2,cid:22,duration:600}]}};
  globalThis.fetch=async(url,options)=>{
   calls.push({url,options});return new Response(JSON.stringify(url.includes('api.bilibili.com')?{code:0,data:{cid:22,subtitle:{subtitles:[{lan:'zh-CN',subtitle_url:'https://i0.hdslb.com/synthetic.json'}]}}}:{body:[{from:1,to:2,content:'字幕'}]}),{headers:{'content-type':'application/json'}});
  };
  const isolatedReader=Function(`return (${module.readVideoPage.toString()})`)();
  const result=await isolatedReader({sourceURL:location.href,token:'cdn-fixture'});
  assert.equal(result.state,'success');assert.equal(calls[0].options.credentials,'include');assert.equal(calls[1].options.credentials,'omit');
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}delete globalThis.__catechoVideoReads;}
});
test('localized Bilibili multipart preserves canonical provenance through locale redirects',async()=>{
 const source='https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU?p=2';
 const snapshot={locationURL:'https://www.bilibili.com/video/BV1BM411G7TU?p=2',initialState:{p:2,videoData:{bvid:'BV1BM411G7TU',title:'繁體分集',pages:[{page:2,cid:22,duration:600}]}},subtitleMetadata:{bvid:'BV1BM411G7TU',cid:22},captionData:{body:[{from:1,to:2,content:'繁體字幕'}]}};
 const result=await parse(snapshot,source);assert.equal(result.state,'success');assert.equal(result.transcript.sourceURL,source);
 snapshot.locationURL='https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU?p=1';assert.equal((await parse(snapshot,source)).error,'chrome_navigation');
});
test('English Bilibili locale redirects retain source and reject different identity or part',async()=>{
 const source='https://www.bilibili.com/en/video/BV1BM411G7TU?p=2';
 const snapshot={initialState:{p:2,videoData:{bvid:'BV1BM411G7TU',title:'Synthetic English page',pages:[{page:2,cid:22,duration:600}]}},subtitleMetadata:{bvid:'BV1BM411G7TU',cid:22},captionData:{body:[{from:1,to:2,content:'合成字幕'}]}};
 for(const prefix of ['', 'en/', 'zh-Hant/']){
  snapshot.locationURL=`https://www.bilibili.com/${prefix}video/BV1BM411G7TU?p=2`;
  const result=await parse(snapshot,source);assert.equal(result.state,'success');assert.equal(result.transcript.sourceURL,source);
 }
 for(const path of ['en/video/BV1BM411G7TU?p=1','en/video/BV0000000000?p=2']){
  snapshot.locationURL='https://www.bilibili.com/'+path;assert.equal((await parse(snapshot,source)).error,'chrome_navigation');
 }
 snapshot.locationURL='https://www.bilibili.com/arbitrary/video/BV1BM411G7TU?p=2';
 assert.equal((await parse(snapshot,source)).state,'error');
});
test('English Bilibili read cancellation follows matching locale redirect only',()=>{
 const savedLocation=globalThis.location,savedJobs=globalThis.__catechoVideoReads;
 const controller=new AbortController();globalThis.__catechoVideoReads=new Map([['english', {controller}]]);
 try{
  globalThis.location={href:'https://www.bilibili.com/video/BV1BM411G7TU?p=1'};
  module.stopVideoRead('english','https://www.bilibili.com/en/video/BV1BM411G7TU?p=2');assert.equal(controller.signal.aborted,false);
  globalThis.location.href='https://www.bilibili.com/video/BV1BM411G7TU?p=2';
  module.stopVideoRead('english','https://www.bilibili.com/en/video/BV1BM411G7TU?p=2');assert.equal(controller.signal.aborted,true);
  assert.equal(globalThis.__catechoVideoReads.has('english'),false);
 }finally{globalThis.location=savedLocation;globalThis.__catechoVideoReads=savedJobs;}
});
test('description expansion happens once before the delayed transcript trigger appears',async()=>{
 const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','fetch','__catechoVideoReads'].map(key=>[key,globalThis[key]]));
 let expanded=0,clicked=0,poll=0;
 const transcriptData={transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentRenderer:{startMs:'1000',endMs:'3000',snippet:{runs:[{text:'完整字幕'}]}}}]}};
 try{
  globalThis.location={href:yt};globalThis.ytInitialPlayerResponse=player();delete globalThis.__catechoVideoReads;
  const expand={click(){expanded++;}},trigger={click(){clicked++;}};
  globalThis.document={
   querySelector:selector=>selector==='ytd-watch-metadata ytd-text-inline-expander#description-inline-expander'?{querySelector:selector=>selector==='tp-yt-paper-button#expand, button#expand'?expand:null}:selector==='ytd-video-description-transcript-section-renderer button'&&expanded&&poll>=1?trigger:null,
   querySelectorAll:selector=>selector==='ytd-transcript-renderer'&&clicked&&poll>=2?[{data:transcriptData}]:[]
  };
  globalThis.fetch=async()=>new Response('<html>No recovered metadata</html>');
  const read=Function(`return (${module.readVideoPage.toString()})`)(),request={sourceURL:yt,token:'description-fixture'};
  assert.equal((await read(request)).state,'pending');assert.equal(expanded,1);assert.equal(clicked,0);
  poll++;assert.equal((await read(request)).state,'pending');assert.equal(clicked,1);
  poll++;assert.equal((await read(request)).state,'success');assert.equal(expanded,1);assert.equal(clicked,1);
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
});
test('reader errors expose bounded stage evidence without source data',async()=>{
 const result=await parse({player:player({captions:{playerCaptionsTracklistRenderer:{captionTracks:[{baseUrl:'https://www.youtube.com/api/timedtext?token=PRIVATE',languageCode:'secret-language'}]}}}),captionData:'{private malformed content'});
 assert.equal(result.diagnostics.metadata,1);assert.equal(result.diagnostics.duration,1);assert.equal(result.diagnostics.tracks,1);
 assert.equal(result.diagnostics.captionBytes,26);assert.equal(result.diagnostics.reason,'transcript_missing');
 assert.equal(JSON.stringify(result.diagnostics).includes('private'),false);assert.ok(JSON.stringify(result.diagnostics).length<512);
 const partial=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments:[],continuations:[{}]}}});
 assert.equal(partial.diagnostics.lists,1);assert.equal(partial.diagnostics.reason,'transcript_partial');
 const invalid=await parse({player:player(),captionData:{events:[{tStartMs:4712000,dDurationMs:1000,segs:[{utf8:'secret'}]}]}});
 assert.equal(invalid.diagnostics.reason,'end_over_duration');assert.equal(invalid.diagnostics.segments,1);
});
test('diagnostic sanitizer drops source fields, invalid codes and unbounded numbers',()=>{
 assert.equal(typeof module.sanitizeVideoDiagnostics,'function');
 const sanitized=module.sanitizeVideoDiagnostics({stage:'caption',reason:'parse_error',captionStatus:403,captionBytes:999999999,tracks:999999999,metadata:1,duration:Infinity,expanded:2,trigger:-1,lists:'200',segments:1,sourceURL:yt,text:'<img secret>',cookie:'private'});
 assert.deepEqual(sanitized,{stage:'caption',reason:'parse_error',captionStatus:403,captionBytes:1048577,tracks:20001,metadata:1,expanded:2,segments:1});
 assert.deepEqual(module.sanitizeVideoDiagnostics({stage:yt,reason:'<img>',captionStatus:999,watchBytes:NaN}),{});
 assert.ok(JSON.stringify(sanitized).length<512);
});
test('browser-mode synthetic failure distinguishes HTTP caption failure from malformed caption parsing and cleanup deletes evidence',async()=>{
 const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','fetch','__catechoVideoReads'].map(key=>[key,globalThis[key]]));
 try{
  for(const [status,body,captionParse]of [[403,'private denied','unavailable'],[200,'{private malformed','parse_error'],[200,'','empty']]){
   globalThis.location={href:yt};globalThis.document={querySelector:()=>null,querySelectorAll:()=>[]};delete globalThis.__catechoVideoReads;
   globalThis.ytInitialPlayerResponse=player({captions:{playerCaptionsTracklistRenderer:{captionTracks:[{baseUrl:'https://www.youtube.com/api/timedtext?token=PRIVATE'}]}}});
   globalThis.fetch=async()=>new Response(body,{status});
   const read=Function(`return (${module.readVideoPage.toString()})`)(),request={sourceURL:yt,token:'evidence-fixture'};
   assert.equal((await read(request)).state,'pending');globalThis.__catechoVideoReads.get(request.token).started-=15001;
   const result=await read(request);
   assert.equal(result.state,'error');assert.equal(result.diagnostics.captionStatus,status);assert.equal(result.diagnostics.captionParse,captionParse);
   assert.equal(result.diagnostics.captionBytes,status===403?0:new TextEncoder().encode(body).length);
   assert.doesNotMatch(JSON.stringify(result.diagnostics),/PRIVATE|private|youtube/);
   module.stopVideoRead(request.token,yt);assert.equal(globalThis.__catechoVideoReads.has(request.token),false);
  }
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
});
test('description expansion ignores arbitrary page more buttons',async()=>{
 const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','fetch','__catechoVideoReads'].map(key=>[key,globalThis[key]]));let clicked=0;
 try{
  globalThis.location={href:yt};globalThis.ytInitialPlayerResponse=player();delete globalThis.__catechoVideoReads;
  globalThis.document={querySelector:()=>null,querySelectorAll:selector=>selector==='button, ytd-menu-service-item-renderer'?[{textContent:'...more',click(){clicked++;}}]:[]};
  globalThis.fetch=async()=>new Response('No metadata');
  const read=Function(`return (${module.readVideoPage.toString()})`)();await read({sourceURL:yt,token:'unrelated-button-fixture'});assert.equal(clicked,0);
 }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
});
test('malformed caption structures never report successful parsing',async()=>{
 const result=await parse({player:player(),captionData:{events:{private:'malformed'}}});
 assert.equal(result.diagnostics.captionParse,'parse_error');
 const bounded=module.sanitizeVideoDiagnostics({stage:'metadata',reason:'end_not_after_start',captionParse:'unavailable',...Object.fromEntries(['watchStatus','watchBytes','captionStatus','captionBytes','tracks','metadata','duration','expanded','trigger','lists','segments','validationIndex','textBytes','durationMs','startMs','endMs'].map(key=>[key,key.endsWith('Status')?599:Number.MAX_SAFE_INTEGER]))});
 assert.equal(Object.keys(bounded).length,19);assert.ok(JSON.stringify(bounded).length<512);
});
for(const stage of ['watch','caption'])for(const boundary of ['response','body'])for(const change of ['navigation','cancel']){
 test(`${stage} ${boundary} fetch stops before inspecting or clicking DOM after ${change}`,async()=>{
  const saved=Object.fromEntries(['location','document','ytInitialPlayerResponse','fetch','__catechoVideoReads'].map(key=>[key,globalThis[key]]));
  const token=`${stage}-${boundary}-${change}`;let changed=false,inspections=0,clicks=0;
  try{
   globalThis.location={href:yt};delete globalThis.__catechoVideoReads;
   const oldPlayer=player({captions:{playerCaptionsTracklistRenderer:{captionTracks:stage==='caption'?[{baseUrl:'https://www.youtube.com/api/timedtext'}]:[]}}});
   globalThis.ytInitialPlayerResponse=stage==='watch'?undefined:oldPlayer;
   const button={textContent:'Show transcript',click(){clicks++;}};
   globalThis.document={
    querySelectorAll(selector){if(changed)inspections++;return selector==='button, ytd-menu-service-item-renderer'?[button]:[];},
    querySelector(selector){if(changed)inspections++;return selector.includes('description-inline-expander')?{querySelector(){return button;}}:selector.includes('transcript-section')?button:null;}
   };
   const interrupt=()=>{
    changed=true;
    if(change==='navigation')globalThis.location.href='https://www.youtube.com/watch?v=aaaaaaaaaaa';
    else module.stopVideoRead(token,yt);
   };
   globalThis.fetch=async()=>{
    if(boundary==='response')interrupt();
    let read=false;
    return {ok:true,status:200,headers:{get:()=>null},body:{getReader:()=>({
     async read(){if(read)return {done:true};read=true;if(boundary==='body')interrupt();return {done:false,value:new TextEncoder().encode(stage==='watch'?`var ytInitialPlayerResponse = ${JSON.stringify(oldPlayer)};`:'{malformed captions')};},
     async cancel(){}
    })}};
   };
   const read=Function(`return (${module.readVideoPage.toString()})`)();
   const result=await read({sourceURL:yt,token});
   assert.equal(clicks,0,'a stale read clicked the replacement page');
   assert.equal(inspections,0,'a stale read inspected the replacement page');
   assert.equal(result.state,'error');
   assert.equal(result.error,change==='navigation'?'chrome_navigation':'chrome_failed');
   assert.equal(result.diagnostics.reason,change==='navigation'?'navigation':'aborted');
  }finally{for(const [key,value]of Object.entries(saved)){if(value===undefined)delete globalThis[key];else globalThis[key]=value;}}
 });
}
test('validation diagnostics identify the rejected bound without exposing cue text',async()=>{
 const valid={start:1,end:3,text:'PRIVATE cue'};
 for(const [reason,item]of [
  ['text_empty',{...valid,text:' '}],['start_nonfinite',{...valid,start:NaN}],
  ['end_nonfinite',{...valid,end:Infinity}],['start_out_of_order',{...valid,start:0.5}],
  ['start_negative',{...valid,start:-1}],['end_not_after_start',{...valid,end:1}],
  ['end_over_duration',{...valid,end:4712.25}],['text_limit',{...valid,text:'X'.repeat(80001)}]
 ]){
  const segments=reason==='start_out_of_order'?[valid,item]:[item];
  // Bilibili subtitle fixtures preserve nonfinite numbers without JSON coercion.
  const result=await parse({initialState:{videoData:{bvid:'BV1BM411G7TU',pages:[{page:1,cid:22,duration:4712}]}},captionData:{body:segments.map(x=>({from:x.start,to:x.end,content:x.text}))}},'https://www.bilibili.com/video/BV1BM411G7TU');
  assert.equal(result.state,'error');assert.equal(result.diagnostics.reason,reason);
  assert.equal(result.diagnostics.validationIndex,segments.length-1);
  assert.equal(result.diagnostics.durationMs,4712000);
  assert.ok(result.diagnostics.textBytes<=80001);
  assert.doesNotMatch(JSON.stringify(result.diagnostics),/PRIVATE|XXXX/);
  assert.deepEqual(module.sanitizeVideoDiagnostics(result.diagnostics),result.diagnostics);
  assert.ok(JSON.stringify(result.diagnostics).length<512);
 }
 assert.deepEqual(module.sanitizeVideoDiagnostics({validationIndex:999999,textBytes:999999,durationMs:999999999,startMs:999999999,endMs:999999999}),{validationIndex:20000,textBytes:80001,durationMs:7200000,startMs:7200001,endMs:7200001});
 assert.deepEqual(module.sanitizeVideoDiagnostics({validationIndex:-1,textBytes:Infinity,durationMs:NaN,startMs:0.5,endMs:'private'}),{});
});
test('first empty full-transcript cue reports numeric view-model shape without extracting alternate text',async()=>{
 const initialSegments=[
  {transcriptSegmentRenderer:{startMs:'0',endMs:'1000',snippet:'valid'}},
  {transcriptSegmentViewModel:{startMs:'1000',endMs:'2000',text:{content:'PRIVATE alternate text'},simpleText:[]}},
  {transcriptSegmentRenderer:{startMs:'2000',endMs:'3000',snippet:{runs:['PRIVATE malformed run']}}}
 ];
 const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments}}});
 assert.equal(result.state,'error');assert.equal(result.diagnostics.reason,'text_empty');assert.equal(result.diagnostics.validationIndex,1);
 const shape=Object.fromEntries(Object.entries(result.diagnostics).filter(([key])=>key.startsWith('cue')));
 assert.deepEqual(shape,{cueKind:2,cueFields:34,cueType0:0,cueType1:2,cueType2:0,cueType3:0,cueType4:0,cueType5:3,cuePartFields:0,cueRuns:0,cueRunType:0,cueRunFields:0});
 assert.doesNotMatch(JSON.stringify(result.diagnostics),/PRIVATE|snippet|transcriptText|formattedText|content/);
 assert.deepEqual(module.sanitizeVideoDiagnostics(result.diagnostics),result.diagnostics);
});
test('malformed renderer shape records bounded string sizes, known masks and first run only',async()=>{
 const item={startMs:'0',endMs:'1000',snippet:{content:{private:'PRIVATE'},simpleText:[],text:42,runs:[{text:{private:'PRIVATE'},content:'PRIVATE',simpleText:'PRIVATE'},'PRIVATE']},text:'私'.repeat(30000),transcriptText:null,content:[],formattedText:false};
 const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentRenderer:item}]}}});
 assert.equal(result.diagnostics.reason,'text_empty');
 const shape=Object.fromEntries(Object.entries(result.diagnostics).filter(([key])=>key.startsWith('cue')));
 assert.deepEqual(shape,{cueKind:1,cueFields:31,cueType0:2,cueType1:1,cueBytes1:80001,cueType2:0,cueType3:3,cueType4:4,cueType5:0,cuePartFields:15,cueRuns:2,cueRunType:2,cueRunFields:6});
 assert.ok(Object.values(shape).every(Number.isSafeInteger));
 assert.doesNotMatch(JSON.stringify(result.diagnostics),/PRIVATE|私|snippet|simpleText|formattedText|content/);
 assert.deepEqual(module.sanitizeVideoDiagnostics(result.diagnostics),result.diagnostics);
 assert.ok(JSON.stringify(result.diagnostics).length<1024);
});
test('cue shape sanitizer allows only explicit integer codes and bounds',()=>{
 const maxima={cueKind:2,cueFields:63,cuePartFields:15,cueRuns:20001,cueRunType:4,cueRunFields:7,...Object.fromEntries(Array.from({length:6},(_,i)=>[`cueType${i}`,4])),...Object.fromEntries(Array.from({length:6},(_,i)=>[`cueBytes${i}`,80001]))};
 assert.deepEqual(module.sanitizeVideoDiagnostics(maxima),maxima);
 for(const invalid of [-1,0.5,NaN,Infinity,'PRIVATE',{},[]])assert.deepEqual(module.sanitizeVideoDiagnostics(Object.fromEntries(Object.keys(maxima).map(key=>[key,invalid]))),{});
 assert.deepEqual(module.sanitizeVideoDiagnostics(Object.fromEntries(Object.entries(maxima).map(([key,max])=>[key,max+1]))),{});
 assert.deepEqual(module.sanitizeVideoDiagnostics({cueKind:0,cueType6:1,cueBytes6:1,cueRaw:'PRIVATE',cueFieldNames:['snippet'],snippet:{content:'PRIVATE'}}),{});
});
test('malformed direct view-model simpleText reports slot five without exposing cue contents',async()=>{
 const simpleText={private:'PRIVATE 私'};
 const result=await parse({player:player(),transcriptData:{transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentViewModel:{startMs:'0',endMs:'1000',simpleText}}]}}});
 assert.equal(result.state,'error');assert.equal(result.diagnostics.reason,'text_empty');
 assert.equal(result.diagnostics.cueKind,2);assert.equal(result.diagnostics.cueFields,32);
 assert.equal(result.diagnostics.cueType5,2);assert.equal(result.diagnostics.cueBytes5,undefined);
 assert.doesNotMatch(JSON.stringify(result.diagnostics),/PRIVATE|私|simpleText/);
 assert.deepEqual(module.sanitizeVideoDiagnostics(result.diagnostics),result.diagnostics);
});
