// Serialized by chrome.scripting into MAIN world. Keep every dependency inside this function.
// snapshot supplies provider data to the same parsers for deterministic, synthetic fixtures.
export async function readVideoPage({sourceURL, token = 'fixture', snapshot}) {
  // Ephemeral fixed fields only: never copy provider strings, URLs, or exceptions here.
  let diagnostics={stage:'metadata',reason:'metadata_missing'};
  const fail = (error,reason=diagnostics.reason) => ({state:'error',error,diagnostics:{...diagnostics,reason}});
  const pending = reason => ({state:'pending',reason,diagnostics:{...diagnostics}});
  const bytes = value => new TextEncoder().encode(value).length;
  const limit = 1048576;
  const identity = value => {
    const url = new URL(value);
    if (url.protocol !== 'https:') throw Error('chrome_navigation');
    if (url.hostname === 'www.youtube.com' && url.pathname === '/watch' && /^[\w-]{11}$/.test(url.searchParams.get('v') || '')) return {provider:'youtube', id:url.searchParams.get('v'), part:1};
    const match = url.pathname.match(/^\/(?:zh-Hant\/)?video\/(BV[0-9A-Za-z]{10})\/?$/);
    if (url.hostname === 'www.bilibili.com' && match && /^[1-9]\d*$/.test(url.searchParams.get('p') || '1')) return {provider:'bilibili', id:match[1], part:Number(url.searchParams.get('p') || 1)};
    throw Error('chrome_navigation');
  };
  const same = value => {const actual=identity(value); return actual.provider===expected.provider && actual.id===expected.id && actual.part===expected.part;};
  let expected;
  try { expected=identity(sourceURL); } catch { return fail('chrome_navigation','navigation'); }
  let session;
  if (!snapshot) {
    const jobs=globalThis.__catechoVideoReads ||= new Map();
    session=jobs.get(token);
    if (!session) {session={controller:new AbortController(), started:Date.now()}; jobs.set(token,session);}
    diagnostics=session.diagnostics ||= diagnostics;
    if (session.controller.signal.aborted) return fail('chrome_failed','aborted');
  }
  const fetchText = async (value, hosts, credentials='include',stage='caption') => {
    diagnostics.stage=stage;diagnostics.reason='fetch_error';
    if(stage==='caption')diagnostics.captionParse='unavailable';
    diagnostics[stage+'Status']=0;diagnostics[stage+'Bytes']=0;
    const url=new URL(value,sourceURL);
    if (url.protocol!=='https:' || !hosts(url.hostname) || url.username || url.password) throw Error('chrome_no_captions');
    const controller=new AbortController();
    const abort=()=>controller.abort();
    session?.controller.signal.addEventListener('abort',abort,{once:true});
    const timeout=setTimeout(abort,5000);
    try {
      const response=await fetch(url.href,{credentials,signal:controller.signal,redirect:'error'});
      diagnostics[stage+'Status']=Number.isInteger(response.status)&&response.status>=100&&response.status<=599?response.status:0;
      if (!response.ok || Number(response.headers.get('content-length'))>limit) throw Error('chrome_no_captions');
      const reader=response.body.getReader(); const chunks=[]; let size=0;
      try {while (true) {const {done,value:chunk}=await reader.read(); if(done) break; size+=chunk.length;diagnostics[stage+'Bytes']=Math.min(size,limit+1); if(size>limit) throw Error('chrome_no_captions'); chunks.push(chunk);}}
      finally {await reader.cancel().catch(()=>{});}
      const data=new Uint8Array(size); let offset=0; for(const chunk of chunks){data.set(chunk,offset);offset+=chunk.length;}
      if(stage==='caption'&&!size)diagnostics.captionParse='empty';
      diagnostics.reason='fetched';return new TextDecoder().decode(data);
    } finally {clearTimeout(timeout);session?.controller.signal.removeEventListener('abort',abort);}
  };
  const fullTranscript = data => {
    diagnostics.stage='ui';diagnostics.reason='transcript_missing';diagnostics.lists=0;
    const queue=[data],seen=new WeakSet(); let count=0;
    while(queue.length && count++<50000){
      const value=queue.pop(); if(!value || typeof value!=='object' || seen.has(value))continue;seen.add(value);
      if(value.transcriptSegmentListRenderer){
        diagnostics.lists++;diagnostics.reason='transcript_partial';
        const list=value.transcriptSegmentListRenderer;
        diagnostics.segments=Math.min(Array.isArray(list.initialSegments)?list.initialSegments.length:0,20001);
        if(list.continuations?.length || !Array.isArray(list.initialSegments) || !list.initialSegments.length || list.initialSegments.length>20000 || list.initialSegments.some(x=>!x.transcriptSegmentRenderer && !x.transcriptSegmentViewModel)) return null;
        diagnostics.reason='parsed';diagnostics.segments=list.initialSegments.length;
        return list.initialSegments.map(x=>{const item=x.transcriptSegmentRenderer||x.transcriptSegmentViewModel;return {start:Number(item.startMs)/1000,end:Number(item.endMs)/1000,text:item.snippet?.content??(item.snippet?.runs||[]).map(r=>r.text||'').join('')};});
      }
      for(const child of Object.values(value))if(child&&typeof child==='object'){if(queue.length>=50000)return null;queue.push(child);}
    }
    return null;
  };
  const parseCaptions = data => {
    diagnostics.stage='caption';diagnostics.reason='parse_error';diagnostics.captionParse='parse_error';
    const parsed=segments=>{diagnostics.captionParse='parsed';return segments;};
    diagnostics.captionBytes=Math.min(bytes(typeof data==='string'?data:JSON.stringify(data)),limit+1);
    if (typeof data==='string') {
      if(bytes(data)>limit)throw Error('chrome_no_captions');
      if(data.trim().startsWith('<')) {
        const xml=new DOMParser().parseFromString(data,'text/xml');
        if(xml.querySelector('parsererror'))throw Error('chrome_no_captions');
        return parsed([...xml.querySelectorAll('text, p')].map(x=>({start:Number(x.getAttribute('start')??Number(x.getAttribute('t'))/1000),end:x.hasAttribute('start')?Number(x.getAttribute('start'))+Number(x.getAttribute('dur')):(Number(x.getAttribute('t'))+Number(x.getAttribute('d')))/1000,text:x.textContent})));
      }
      data=JSON.parse(data);
    }
    if(data?.events) return parsed(data.events.filter(x=>Array.isArray(x.segs)&&x.segs.some(s=>s.utf8?.trim())).map(x=>({start:Number(x.tStartMs)/1000,end:(Number(x.tStartMs)+Number(x.dDurationMs))/1000,text:x.segs.map(s=>s.utf8||'').join('')})));
    if(data?.body) return parsed(data.body.map(x=>({start:x.from,end:x.to,text:x.content})));
    diagnostics.captionParse='unsupported';
    return null;
  };
  try {
    if(!same(snapshot?.locationURL || (snapshot?sourceURL:location.href)))return fail('chrome_navigation','navigation');
    if(snapshot && bytes(JSON.stringify(snapshot))>limit)return fail('chrome_no_captions','response_limit');
    if(!snapshot)for(const media of document.querySelectorAll('video'))media.pause();
    let duration,title,language,segments;
    if(expected.provider==='youtube'){
      let player=snapshot?.player;
      if(!snapshot){
        try{player=session.recoveredPlayer || document.querySelector('#movie_player')?.getPlayerResponse?.() || globalThis.ytInitialPlayerResponse;}catch{}
        // Some installed add-ons replace the public player response. Recover only matching
        // first-party watch HTML, once; never fabricate client tokens or export session data.
        if(!session.freshTried && (!player?.videoDetails || !player.captions)){
          session.freshTried=true;
          try{
            const html=await fetchText(sourceURL,h=>h==='www.youtube.com','include','watch');
            const marker=/(?:var\s+ytInitialPlayerResponse\s*=|ytInitialPlayerResponse\s*=)\s*/g;
            let match;
            while((match=marker.exec(html))){
              const start=marker.lastIndex; if(html[start]!=='{')continue;
              let depth=0,quoted=false,escaped=false;
              for(let i=start;i<html.length;i++){
                const c=html[i]; if(quoted){if(escaped)escaped=false;else if(c==='\\')escaped=true;else if(c==='"')quoted=false;continue;}
                if(c==='"')quoted=true;else if(c==='{')depth++;else if(c==='}'&&!--depth){const fresh=JSON.parse(html.slice(start,i+1));if(fresh.videoDetails?.videoId===expected.id)player=session.recoveredPlayer=fresh;break;}
              }
              if(player?.captions)break;
            }
          }catch{}
        }
      }
      diagnostics.stage='metadata';diagnostics.metadata=player?.videoDetails?1:0;diagnostics.duration=Number(player?.videoDetails?.lengthSeconds)>0?1:0;
      if(!player?.videoDetails){
        diagnostics.reason='metadata_missing';
        if(!snapshot)return pending(document.querySelector('#captcha, form[action*="sorry"]')?'chrome_verification':'preparing');
        return fail('chrome_no_captions');
      }
      if(player.videoDetails.videoId!==expected.id)return fail('chrome_navigation','navigation');
      duration=Number(player.videoDetails.lengthSeconds); title=player.videoDetails.title||'YouTube video';
      if(player.playabilityStatus?.status==='LOGIN_REQUIRED')return pending('chrome_verification');
      const tracks=player.captions?.playerCaptionsTracklistRenderer?.captionTracks || [];
      diagnostics.tracks=Math.min(tracks.length,20001);
      const track=tracks[0]; language=track?.languageCode;
      let data=snapshot?.captionData;
      if(!data && track && !snapshot){
        try{const url=new URL(track.baseUrl);url.searchParams.set('fmt','json3');data=await fetchText(url.href,h=>h==='www.youtube.com'||h==='youtube.com');}catch{}
      }
      if(data){try{segments=parseCaptions(data);}catch{}}
      if(segments?.length)diagnostics.segments=Math.min(segments.length,20001);
      if(!segments?.length){
        let transcriptData=snapshot?.transcriptData;
        if(!snapshot){
          const renderers=[...document.querySelectorAll('ytd-transcript-renderer')];
          transcriptData=renderers.map(x=>x.data);
          if(!session.descriptionExpanded){
            // Only the first-party watch description expander, never arbitrary 'more' text.
            const description=document.querySelector('ytd-watch-metadata ytd-text-inline-expander#description-inline-expander');
            const expand=description?.querySelector('tp-yt-paper-button#expand, button#expand');
            diagnostics.expanded=expand?1:0;
            if(expand){expand.click();session.descriptionExpanded=true;diagnostics.expanded=2;}
          }
          if(!session.uiRequested){
            const button=document.querySelector('ytd-video-description-transcript-section-renderer button') || [...document.querySelectorAll('button, ytd-menu-service-item-renderer')].find(x=>/^(show transcript|显示转录文稿|显示文字记录|顯示轉錄稿|顯示逐字稿)$/i.test((x.textContent||'').trim()));
            diagnostics.trigger=button?1:0;
            if(button){button.click();session.uiRequested=true;diagnostics.trigger=2;}
          }
        }
        segments=fullTranscript(transcriptData);
        if(!segments?.length && !snapshot && Date.now()-session.started<15000)return pending('preparing');
      }
    }else{
      const initial=snapshot?.initialState || globalThis.__INITIAL_STATE__;
      const video=initial?.videoData;
      diagnostics.stage='metadata';diagnostics.metadata=video?1:0;
      if(!video)return snapshot?fail('chrome_no_captions','metadata_missing'):pending('preparing');
      if(video.bvid!==expected.id || (initial.bvid && initial.bvid!==expected.id) || (initial.p && Number(initial.p)!==expected.part))return fail('chrome_navigation','navigation');
      const page=video.pages?.find(x=>Number(x.page)===expected.part);
      if(!page || !Number.isSafeInteger(Number(page.cid)))return fail('chrome_navigation','navigation');
      duration=Number(page.duration);diagnostics.duration=Number.isFinite(duration)&&duration>0?1:0;title=video.title||'Bilibili video';
      let metadata=snapshot?.subtitleMetadata,data=snapshot?.captionData;
      if(!snapshot){
        try{
          const response=JSON.parse(await fetchText(`https://api.bilibili.com/x/player/v2?bvid=${expected.id}&cid=${page.cid}`,h=>h==='api.bilibili.com','include','watch'));
          if(response.code!==0)return pending('chrome_verification');
          metadata={...response.data,bvid:expected.id,cid:response.data.cid??Number(page.cid)};
          diagnostics.tracks=Math.min(metadata.subtitle?.subtitles?.length||0,20001);
          const subtitle=metadata.subtitle?.subtitles?.[0];language=subtitle?.lan;
          if(subtitle?.subtitle_url)data=await fetchText(subtitle.subtitle_url,h=>h.endsWith('.hdslb.com'),'omit');
        }catch{return fail('chrome_no_captions');}
      }
      if(metadata && (metadata.bvid!==expected.id || Number(metadata.cid)!==Number(page.cid)))return fail('chrome_navigation','navigation');
      if(data)segments=parseCaptions(data);
    }
    diagnostics.stage='validate';
    diagnostics.duration=Number.isFinite(duration)&&duration>0&&duration<=7200?1:0;
    if(!diagnostics.duration)return fail('chrome_no_captions','duration_invalid');
    if(Array.isArray(segments))diagnostics.segments=Math.min(segments.length,20001);
    else diagnostics.segments ||= 0;
    if(!Array.isArray(segments)||!segments.length||segments.length>20000)return fail('chrome_no_captions',segments?.length?'segments_invalid':diagnostics.reason==='transcript_partial'?'transcript_partial':'transcript_missing');
    let previous=-1,total=0;
    for(const item of segments){
      if(typeof item.text!=='string')return fail('chrome_no_captions','text_invalid');
      item.text=item.text.trim();total+=bytes(item.text);
      if(!item.text || !Number.isFinite(item.start)||!Number.isFinite(item.end)||item.start<previous||item.start<0||item.end<=item.start||item.end>duration||total>80000)return fail('chrome_no_captions','bounds_invalid');
      previous=item.start;
    }
    if(bytes(title)>4096 || (language && bytes(language)>64))return fail('chrome_no_captions','metadata_invalid');
    if(!snapshot && (session.controller.signal.aborted || !same(location.href)))return fail('chrome_navigation','navigation');
    const transcript={schemaVersion:1,sourceURL,title,method:'captions',segments,...(language?{language}:{})};
    if(bytes(JSON.stringify(transcript))>limit-1024)return fail('chrome_no_captions','response_limit');
    return {state:'success',transcript,duration};
  }catch{return fail('chrome_no_captions','exception');}
}

export function stopVideoRead(token, sourceURL) {
  if(sourceURL){
    try{const actual=new URL(location.href),expected=new URL(sourceURL);
      if(actual.origin!==expected.origin || actual.pathname.replace(/^\/zh-Hant\/video\//,'/video/').replace(/\/$/,'')!==expected.pathname.replace(/^\/zh-Hant\/video\//,'/video/').replace(/\/$/,'') || (actual.hostname==='www.youtube.com'?actual.searchParams.get('v')!==expected.searchParams.get('v'):(actual.searchParams.get('p')||'1')!==(expected.searchParams.get('p')||'1')))return;
    }catch{return;}
  }
  const jobs=globalThis.__catechoVideoReads;
  jobs?.get(token)?.controller.abort();
  jobs?.delete(token);
}

// Treat MAIN-world diagnostics as untrusted again at both extension boundaries.
export function sanitizeVideoDiagnostics(value) {
  if(!value || typeof value!=='object')return {};
  const result={};
  if(['watch','metadata','caption','ui','validate'].includes(value.stage))result.stage=value.stage;
  if(['metadata_missing','fetch_error','fetched','parse_error','parsed','transcript_missing','transcript_partial','duration_invalid','segments_invalid','text_invalid','bounds_invalid','metadata_invalid','response_limit','navigation','exception','aborted'].includes(value.reason))result.reason=value.reason;
  if(['unavailable','empty','parse_error','parsed','unsupported'].includes(value.captionParse))result.captionParse=value.captionParse;
  const bounds={watchStatus:599,watchBytes:1048577,captionStatus:599,captionBytes:1048577,tracks:20001,metadata:1,duration:1,expanded:2,trigger:2,lists:50000,segments:20001};
  for(const [key,max]of Object.entries(bounds)){
    const n=value[key];
    if(Number.isSafeInteger(n)&&n>=0&&(!key.endsWith('Status') || n===0 || (n>=100&&n<=599)))result[key]=Math.min(n,max);
  }
  return result;
}
