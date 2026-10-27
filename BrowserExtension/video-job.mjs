import {sanitizeVideoDiagnostics} from './video-reader.mjs';
export function mountVideoJobPage(api,doc) {
  const status=doc.querySelector('#status'),source=doc.querySelector('#source');
  const enable=doc.querySelector('#enable'),cancel=doc.querySelector('#cancel');
  const details=doc.querySelector('#details'),diagnostics=doc.querySelector('#diagnostics');
  details.hidden=true;
  const errors={
    chrome_permission:'Site access was not enabled. Start a new read in Catecho when you are ready.',
    chrome_verification:'Chrome needs sign-in or human verification. Open the video in Chrome, complete verification, then retry in Catecho.',
    chrome_no_captions:'A complete caption transcript is not available to Catecho for this video.',
    chrome_navigation:'The video tab changed. Start a new read in Catecho for the video you want.',
    chrome_timeout:'The video did not provide a transcript in time. Start a new read in Catecho to retry.',
    chrome_failed:'Catecho could not connect or read this video. Check the companion setup, then start a new read.'
  };
  let port,origins,finished=false;
  try{port=api.runtime.connect({name:'catecho-video-job'});}catch{status.textContent=errors.chrome_failed;cancel.disabled=true;return;}
  port.onMessage.addListener(message=>{
    if(message.sourceURL){
      source.textContent=message.sourceURL;source.removeAttribute('href');
      try{const url=new URL(message.sourceURL);
        if(url.protocol==='https:' && ['www.youtube.com','www.bilibili.com'].includes(url.hostname) && !url.username && !url.password)source.href=url.href;
      }catch{}
    }
    if(message.state==='permission'){
      origins=message.origins;enable.hidden=false;
      status.textContent='Enable access once so Catecho can read captions for links you submit from this site.';
    }else if(message.state==='preparing'){
      enable.hidden=true;
      status.textContent=message.reason==='chrome_verification'?'Complete sign-in or human verification in the video tab. Catecho is waiting.':'Preparing the video and looking for a complete caption transcript…';
    }else if(message.state==='error'){
      finished=true;enable.hidden=true;cancel.disabled=true;status.textContent=errors[message.error]||errors.chrome_failed;
      const fields=Object.entries(sanitizeVideoDiagnostics(message.diagnostics));
      diagnostics.textContent=fields.map(([key,value])=>`${key}: ${value}`).join('\n');
      details.hidden=!fields.length;
    }else if(message.state==='success'){
      finished=true;enable.hidden=true;cancel.disabled=true;status.textContent='Transcript sent to Catecho.';
    }else if(message.state==='closed'){
      finished=true;enable.hidden=true;cancel.disabled=true;
      if(!message.success && !status.textContent.includes('Catecho could not') && !Object.values(errors).includes(status.textContent))status.textContent='Video read cancelled.';
    }
  });
  enable.addEventListener('click',async()=>{
    if(finished||!origins)return;
    enable.disabled=true;
    try{
      // Call directly in this click handler, before awaiting anything: Chrome requires a gesture.
      const granted=await api.permissions.request({origins});
      port.postMessage({type:'permission',granted});
    }catch{try{port.postMessage({type:'permission',granted:false});}catch{status.textContent=errors.chrome_failed;}}
  });
  cancel.addEventListener('click',()=>{if(!finished){cancel.disabled=true;status.textContent='Cancelling…';try{port.postMessage({type:'cancel'});}catch{status.textContent=errors.chrome_failed;}}});
  port.onDisconnect.addListener(()=>{if(!finished){finished=true;enable.hidden=true;cancel.disabled=true;status.textContent=errors.chrome_failed;}});
  return port;
}
if(typeof document!=='undefined' && typeof chrome!=='undefined')mountVideoJobPage(chrome,document);
