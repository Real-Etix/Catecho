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
  for(let poll=0;poll<3;poll++)assert.deepEqual(await isolatedReader({sourceURL:yt,token:'missing-metadata-fixture'}),{state:'pending',reason:'preparing'});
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
   assert.deepEqual(await isolatedReader(request),{state:'pending',reason:'preparing'});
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
  assert.deepEqual(await isolatedReader(request),{state:'pending',reason:'preparing'});
  transcriptData={transcriptSegmentListRenderer:{initialSegments:[{transcriptSegmentRenderer:{startMs:'1000',endMs:'3000',snippet:{runs:[{text:'不能误用的字幕'}]}}}]}};
  assert.deepEqual(await isolatedReader(request),{state:'pending',reason:'preparing'});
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
