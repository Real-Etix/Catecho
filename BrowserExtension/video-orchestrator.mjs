import {readVideoPage, stopVideoRead, sanitizeVideoDiagnostics} from './video-reader.mjs';
const codes=new Set(['chrome_permission','chrome_verification','chrome_no_captions','chrome_navigation','chrome_timeout','chrome_failed']);
const code=value=>codes.has(value)?value:'chrome_failed';
const uuid=/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
export function providerOrigins(sourceURL) {
  const url=new URL(sourceURL);
  if(url.protocol==='https:' && url.hostname==='www.youtube.com' && url.pathname==='/watch' && /^[\w-]{11}$/.test(url.searchParams.get('v')||''))return ['https://www.youtube.com/*'];
  if(url.protocol==='https:' && url.hostname==='www.bilibili.com' && /^\/(?:(?:zh-Hant|en)\/)?video\/BV[0-9A-Za-z]{10}\/?$/.test(url.pathname))return ['https://www.bilibili.com/*','https://api.bilibili.com/*','https://*.hdslb.com/*'];
  throw Error('chrome_navigation');
}
export function isJobPage(api,sender,jobID) {
  return uuid.test(jobID) && sender?.id===api.runtime.id && sender.url===api.runtime.getURL(`video-job.html#${jobID}`);
}
function sameVideo(a,b){
  try{
    const x=new URL(a),y=new URL(b);
    return x.protocol===y.protocol&&x.hostname===y.hostname&&x.pathname.replace(/^\/(?:zh-Hant|en)\/video\//,'/video/').replace(/\/$/,'')===y.pathname.replace(/^\/(?:zh-Hant|en)\/video\//,'/video/').replace(/\/$/,'') && (x.hostname==='www.youtube.com'?x.searchParams.get('v')===y.searchParams.get('v'):(x.searchParams.get('p')||'1')===(y.searchParams.get('p')||'1'));
  }catch{return false;}
}

// One instance owns exactly one native connection and newly created video tab.
export class VideoJob {
  constructor(api,page,jobID,{pollMS=500,nativeTimeoutMS=3000}={}){
    this.api=api;this.page=page;this.jobID=jobID;this.pollMS=pollMS;this.nativeTimeoutMS=nativeTimeoutMS;
    this.abort=new AbortController();this.queue=Promise.resolve();this.connected=false;this.claimed=false;
    this.onPageDisconnect=()=>{this.pageGone=true;this.cancel();};
    this.onPageMessage=message=>{
      if(message?.type==='cancel')this.cancel();
      if(message?.type==='permission')this.permissionReply?.(message.granted===true);
    };
    this.onUpdated=(id,change)=>{if(!this.cleaning && id===this.tabID && change.url && !sameVideo(change.url,this.sourceURL))this.cancel('chrome_navigation');};
    this.onRemoved=id=>{if(!this.cleaning && id===this.tabID)this.cancel('chrome_navigation');};
  }
  emit(message){if(!this.pageGone)try{this.page.postMessage(message);}catch{this.onPageDisconnect();}}
  cancel(error){this.cancelled=true;this.cancelError ||= error;this.abort.abort();}
  check(){if(this.abort.signal.aborted)throw Error(this.cancelError||'cancelled');}
  wait(ms){return new Promise(resolve=>{
    if(this.abort.signal.aborted)return resolve();
    const done=()=>{clearTimeout(timer);this.abort.signal.removeEventListener('abort',done);resolve();};
    const timer=setTimeout(done,ms);this.abort.signal.addEventListener('abort',done,{once:true});
  });}
  interruptible(promise){
    return new Promise((resolve,reject)=>{
      const abort=()=>reject(Error(this.cancelError||'cancelled'));
      promise.then(resolve,reject).finally(()=>this.abort.signal.removeEventListener('abort',abort));
      if(this.abort.signal.aborted){abort();return;}
      this.abort.signal.addEventListener('abort',abort,{once:true});
    });
  }
  request(operation,extra={}){
    const perform=()=>new Promise((resolve,reject)=>{
      if(!this.connected)return reject(Error('chrome_failed'));
      const finish=(error,value)=>{clearTimeout(timer);this.pending=null;error?reject(Error(code(error))):resolve(value);};
      const timer=setTimeout(()=>{finish('chrome_failed');this.connected=false;try{this.native.disconnect();}catch{}},this.nativeTimeoutMS);
      this.pending={operation,finish};
      try{this.native.postMessage({type:'video-job',operation,jobID:this.jobID,...extra});}catch{finish('chrome_failed');}
    });
    const result=this.queue.then(perform);this.queue=result.catch(()=>{});return result;
  }
  async monitor(){
    while(!this.abort.signal.aborted){
      await this.wait(this.pollMS);if(this.abort.signal.aborted)break;
      try{const response=await this.request('status');if(response.cancelled)this.cancel();}
      catch{this.cancel('chrome_failed');}
    }
  }
  async permission(){
    const origins=providerOrigins(this.sourceURL);
    if(await this.api.permissions.contains({origins}))return;
    this.emit({state:'permission',sourceURL:this.sourceURL,origins});
    const granted=await new Promise(resolve=>{
      const done=value=>{this.abort.signal.removeEventListener('abort',abort);this.permissionReply=null;resolve(value);};
      const abort=()=>done(false);this.permissionReply=done;
      if(this.abort.signal.aborted)abort();else this.abort.signal.addEventListener('abort',abort,{once:true});
    });
    this.check();
    if(!granted || !await this.api.permissions.contains({origins}))throw Error('chrome_permission');
  }
  matches(tab){
    if(tab.pendingUrl && !sameVideo(tab.pendingUrl,this.sourceURL))return false;
    return sameVideo(tab.url,this.sourceURL) || ((!tab.url || tab.url==='about:blank')&&sameVideo(tab.pendingUrl,this.sourceURL));
  }
  async run(){
    if(!isJobPage(this.api,this.page.sender,this.jobID)){this.emit({state:'error',error:'chrome_failed'});return;}
    this.page.onMessage.addListener(this.onPageMessage);this.page.onDisconnect.addListener(this.onPageDisconnect);
    this.api.tabs.onUpdated.addListener(this.onUpdated);this.api.tabs.onRemoved.addListener(this.onRemoved);
    let monitor,deadline,success=false;
    try{
      this.native=this.api.runtime.connectNative('com.catecho.reader');this.connected=true;
      this.onNativeMessage=value=>{
        if(!this.pending)return;
        if(value?.operation!==this.pending.operation){this.pending.finish('chrome_failed');this.cancel('chrome_failed');return;}
        this.pending.finish(value.ok===true?null:code(value.error),value);
      };
      this.onNativeDisconnect=()=>{this.connected=false;this.pending?.finish('chrome_failed');this.cancel('chrome_failed');};
      this.native.onMessage.addListener(this.onNativeMessage);this.native.onDisconnect.addListener(this.onNativeDisconnect);
      const {request}=await this.request('claim');this.claimed=true;
      if(request?.jobID!==this.jobID || !Number.isFinite(request.expiresAt) || request.expiresAt*1000<=Date.now())throw Error('chrome_failed');
      providerOrigins(request.sourceURL);this.sourceURL=request.sourceURL;
      deadline=setTimeout(()=>this.cancel(this.lastReason==='chrome_verification'?'chrome_verification':'chrome_timeout'),Math.min(180000,request.expiresAt*1000-Date.now()));
      monitor=this.monitor();this.check();await this.permission();this.check();
      this.emit({state:'preparing',sourceURL:this.sourceURL});
      const tab=await this.api.tabs.create({url:this.sourceURL,active:true});this.tabID=tab.id;this.check();
      while(true){
        this.check();const current=await this.api.tabs.get(this.tabID);
        if(!this.matches(current))throw Error('chrome_navigation');
        if(!sameVideo(current.url,this.sourceURL)){await this.wait(this.pollMS);continue;}
        let result;
        try{result=(await this.interruptible(this.api.scripting.executeScript({target:{tabId:this.tabID},world:'MAIN',func:readVideoPage,args:[{sourceURL:this.sourceURL,token:this.jobID}]})))[0]?.result;}
        catch{this.check();await this.wait(this.pollMS);continue;}
        this.check();
        if(result?.diagnostics)this.diagnostics=sanitizeVideoDiagnostics(result.diagnostics);
        if(result?.state==='success'){
          await this.request('complete',{transcript:result.transcript,duration:result.duration});success=true;this.emit({state:'success'});break;
        }
        if(result?.state==='error')throw Error(code(result.error));
        this.lastReason=result?.reason;this.emit({state:'preparing',reason:this.lastReason,sourceURL:this.sourceURL});await this.wait(this.pollMS);
      }
    }catch(error){
      if(error.message!=='cancelled'){
        const errorCode=code(error.message);this.emit({state:'error',error:errorCode,sourceURL:this.sourceURL,diagnostics:this.diagnostics});
        if(this.claimed&&this.connected)try{await this.request('fail',{error:errorCode});}catch{}
      }
    }finally{
      this.cleaning=true;this.abort.abort();clearTimeout(deadline);await monitor;
      // Creation is awaited above even when cancelled, so a late-created tab remains owned.
      if(this.tabID!==undefined){
        try{
          const tab=await this.api.tabs.get(this.tabID);
          if(this.matches(tab)){
            if(sameVideo(tab.url,this.sourceURL))await this.api.scripting.executeScript({target:{tabId:this.tabID},world:'MAIN',func:stopVideoRead,args:[this.jobID,this.sourceURL]}).catch(()=>{});
            const still=await this.api.tabs.get(this.tabID);
            if(this.matches(still))await this.api.tabs.remove(this.tabID);
          }
        }catch{}
      }
      let acknowledged=false;
      if(this.claimed&&this.connected)try{await this.request('closed');acknowledged=true;}catch{}
      this.page.onMessage.removeListener(this.onPageMessage);this.page.onDisconnect.removeListener(this.onPageDisconnect);
      this.api.tabs.onUpdated.removeListener(this.onUpdated);this.api.tabs.onRemoved.removeListener(this.onRemoved);
      if(this.native){this.native.onMessage.removeListener(this.onNativeMessage);this.native.onDisconnect.removeListener(this.onNativeDisconnect);try{this.native.disconnect();}catch{}}
      this.connected=false;
      this.emit({state:'closed',success,acknowledged});
      if(acknowledged&&(success||(this.cancelled&&!this.cancelError))&&this.page.sender.tab?.id!==undefined){
        try{const tab=await this.api.tabs.get(this.page.sender.tab.id);if(tab.url===this.page.sender.url)await this.api.tabs.remove(tab.id);}catch{}
      }
    }
  }
}

export function installVideoJobs(api){
  api.runtime.onConnect.addListener(page=>{
    if(page.name!=='catecho-video-job')return;
    let jobID;
    try{jobID=new URL(page.sender.url).hash.slice(1);}catch{return;}
    if(!isJobPage(api,page.sender,jobID)){try{page.disconnect();}catch{}return;}
    const job=new VideoJob(api,page,jobID);job.run();
  });
}
