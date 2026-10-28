#!/usr/bin/env python3
"""Private one-shot media helper. Never reads browser state or user configuration."""
import argparse, contextlib, json, logging, math, os, re, shutil, signal, subprocess, sys
from pathlib import Path
from urllib.parse import urlparse, parse_qs
MAX_MEDIA=512*1024*1024
class MediaError(Exception):
    def __init__(self, message, code='invalid_input'):
        super().__init__(message)
        self.code = code


def canonical_url(value):
    p=urlparse(value)
    if p.scheme!='https' or p.username or p.password or p.port not in (None,443) or p.fragment or 'list' in parse_qs(p.query):
        raise MediaError('Use a public HTTPS video link without a playlist.')
    host=p.hostname
    if host in ('youtube.com','www.youtube.com','m.youtube.com','youtu.be'):
        vid=p.path.strip('/') if host=='youtu.be' else (parse_qs(p.query).get('v',[''])[0] if p.path=='/watch' else p.path.removeprefix('/shorts/'))
        if not re.fullmatch(r'[A-Za-z0-9_-]{11}',vid): raise MediaError('Use a canonical YouTube video link.')
        return 'https://www.youtube.com/watch?v='+vid
    if host in ('bilibili.com','www.bilibili.com'):
        m=re.fullmatch(r'/((?:zh-Hant|en)/)?video/(BV[A-Za-z0-9]{10}|av[0-9]+)/?',p.path)
        # BV identity is required by the reused public subtitle endpoint.
        if not m or not m[2].startswith('BV'):raise MediaError('Use a canonical Bilibili BV video link.')
        page=parse_qs(p.query).get('p',['1'])[0]
        if not page.isdigit() or not 1<=int(page)<=10000:raise MediaError('Invalid Bilibili part.')
        return 'https://www.bilibili.com/'+(m[1] or '')+'video/'+m[2]+ ('?p='+str(int(page)) if page!='1' else '')
    raise MediaError('Only YouTube and Bilibili video links are supported; choose a local file instead.')

def validate_segments(segments):
    if not segments or len(segments)>20000:raise MediaError('Transcript is empty or too large; choose shorter media.', 'no_speech' if not segments else 'too_large')
    out=[]; total=0
    for seg in segments:
        d=seg if isinstance(seg,dict) else vars(seg)
        a,b,t=d.get('start'),d.get('end'),d.get('text')
        if any(isinstance(x,bool) or not isinstance(x,(float,int)) or not math.isfinite(x) for x in (a,b)) or not 0<=a<b<=7200 or not isinstance(t,str) or not t.strip():
            raise MediaError('Media returned invalid or empty transcript segments.')
        total+=len(t.strip().encode('utf-8'))+1
        if total>80000:raise MediaError('Transcript exceeds 80,000 bytes; choose shorter media.', 'too_large')
        out.append(dict(start=float(a),end=float(b),text=t.strip()))
    return out

def check_file(path):
    if not path.is_file() or path.stat().st_size>MAX_MEDIA:raise MediaError('Media file is missing or exceeds 512 MiB.', 'too_large')

def process(request, backend):
    if not isinstance(request,dict) or type(request.get('schemaVersion')) is not int or request.get('schemaVersion')!=1 or request.get('kind') not in ('url','file') or not isinstance(request.get('value'),str):raise MediaError('Invalid media request.')
    url=None;title='Local media';method='whisper'
    if request['kind']=='url':
        url=canonical_url(request['value']);title='Video'
        result=backend.captions(url)
        if result is not None:method='captions'
        else:
            try:
                path,title=backend.download(url)
            except MediaError:
                raise
            except Exception:
                raise MediaError('Public video access is unavailable; choose a local audio/video file.', 'access_unavailable') from None
            result=backend.transcribe(path)
    else:
        path=Path(request['value'])
        if not path.is_absolute():raise MediaError('Choose an absolute local media path.')
        check_file(path);result=backend.transcribe(path)
    output=dict(schemaVersion=1,title=title[:512],sourceURL=url,language=result.language,method=method,segments=validate_segments(result.segments))
    if output['language'] is not None and (not isinstance(output['language'],str) or len(output['language'])>64):raise MediaError('Invalid transcript language.')
    if len(json.dumps(output,ensure_ascii=False).encode())>1024*1024:raise MediaError('Transcript is too large; choose shorter media.')
    return output

class QuietLogger:
    def debug(self,*a,**k):pass
    info=warning=error=debug

class Backend:
    def __init__(self,runtime):
        if not (runtime/'config.json').is_file():
            raise MediaError('Run setup-reader-media.sh before reading media.', 'runtime_missing')
        config=json.loads((runtime/'config.json').read_text())
        self.model=Path(config['modelPath']);self.ffmpeg=config['ffmpegPath']
        self.js_runtime=config.get('jsRuntimePath','')
        if not self.js_runtime or not Path(self.js_runtime).is_absolute() or not os.access(self.js_runtime,os.X_OK):
            raise MediaError('Run setup-reader-media.sh to configure Node 22 or newer.', 'runtime_missing')
        if not Path(self.ffmpeg).is_file() or not Path(self.ffmpeg).with_name('ffprobe').is_file():
            raise MediaError('FFmpeg is missing; run setup again.', 'ffmpeg_missing')
        if not self.model.is_absolute() or not (self.model/'model.bin').is_file():raise MediaError('Run setup-reader-media.sh to install the local base model.', 'runtime_missing')
    def captions(self,url):
        # Captions are an independent source: a blocked downloader must not gate them.
        parsed = urlparse(url)
        if parsed.hostname == 'www.youtube.com':
            from vendor.youtube_subtitle import YouTubeSubtitleFetcher
            identity = parse_qs(parsed.query)['v'][0]
            result = YouTubeSubtitleFetcher().fetch_subtitles(identity)
        else:
            from vendor.bilibili_subtitle import BilibiliSubtitleFetcher, InvalidPartError, BilibiliAccessError
            identity = parsed.path.rstrip('/').split('/')[-1]
            try:
                result = BilibiliSubtitleFetcher().fetch_subtitles(url)
            except BilibiliAccessError:
                # Caption and video delivery may have different access rules.
                # Allow the existing single bounded downloader attempt.
                return None
            except InvalidPartError:
                raise MediaError('The requested Bilibili video part does not exist.', 'invalid_input') from None
        if result is None:
            return None
        metadata = result.raw or {}
        if metadata.get('video_id') != identity:
            raise MediaError('Caption source identity could not be verified.', 'access_unavailable')
        if parsed.hostname == 'www.bilibili.com' and metadata.get('p') != int(parse_qs(parsed.query).get('p',['1'])[0]):
            raise MediaError('Caption video part could not be verified.', 'access_unavailable')
        duration = metadata.get('duration')
        if isinstance(duration,bool) or not isinstance(duration,(int,float)) or not math.isfinite(duration) or duration<=0:
            raise MediaError('Caption video duration could not be verified.', 'access_unavailable')
        if duration>7200:
            raise MediaError('Video exceeds two hours; choose shorter media.', 'too_long')
        return result
    def download(self,url):
        from yt_dlp import YoutubeDL
        def bounded(info,*,incomplete=False):
            duration=info.get('duration')
            if duration is None and incomplete:return None
            if isinstance(duration,bool) or not isinstance(duration,(int,float)) or not math.isfinite(duration) or duration<=0:
                raise MediaError('Public video duration is unavailable.', 'access_unavailable')
            if duration>7200:raise MediaError('Media exceeds two hours.', 'too_long')
            if (info.get('filesize') or info.get('filesize_approx') or 0)>MAX_MEDIA:raise MediaError('Media exceeds 512 MiB.', 'too_large')
        def progress(data):
            if max(data.get('downloaded_bytes') or 0,data.get('total_bytes') or 0,data.get('total_bytes_estimate') or 0)>MAX_MEDIA:raise MediaError('Media exceeds 512 MiB.', 'too_large')
            if sum(p.stat().st_size for p in Path.cwd().glob('media*') if p.is_file())>MAX_MEDIA:raise MediaError('Media exceeds 512 MiB.', 'too_large')
        # Adapted BiliNote YoutubeDownloader option/extract_info flow; fixed private output and bounds.
        opts=dict(format='bestaudio[ext=m4a]/bestaudio/best',outtmpl=str(Path.cwd()/'media.%(ext)s'),noplaylist=True,quiet=True,no_warnings=True,logger=QuietLogger(),max_filesize=MAX_MEDIA,match_filter=bounded,progress_hooks=[progress],socket_timeout=15,retries=1,fragment_retries=1,cachedir=False,ffmpeg_location=self.ffmpeg,proxy='',ignoreconfig=True,js_runtimes={'node':{'path':self.js_runtime}},remote_components=[])
        with YoutubeDL(opts) as ydl:
            public_info = None
            if urlparse(url).hostname == 'www.bilibili.com':
                from bilibili_page import fetch_audio_info, PageMediaError
                try:
                    public_info = fetch_audio_info(url)
                except PageMediaError as error:
                    raise MediaError(str(error), error.code) from None
            # yt-dlp's Bilibili extractor does not match the localized URL form.
            # Preserve the user's public source URL; only adapt the extractor input.
            download_url=re.sub(r'^https://www\.bilibili\.com/(?:zh-Hant|en)/video/', 'https://www.bilibili.com/video/', url)
            info=ydl.process_ie_result(public_info,download=True) if public_info else ydl.extract_info(download_url,download=True)
            if not info or info.get('_type') in ('playlist','multi_video'):raise MediaError('Use a single public video or a local file.')
            path=Path(ydl.prepare_filename(info));check_file(path)
            return path,'Video'
    def transcribe(self,path):
        check_file(path)
        probe=str(Path(self.ffmpeg).with_name('ffprobe'))
        data=subprocess.run([probe,'-v','error','-show_entries','format=duration','-of','json',str(path)],capture_output=True,timeout=30,check=True)
        duration=float(json.loads(data.stdout)['format']['duration'])
        if not math.isfinite(duration) or not 0<duration<=7200:raise MediaError('Media exceeds two hours or has no usable duration.', 'too_long')
        from vendor.whisper import WhisperTranscriber, TranscriptionLimitError
        try:
            return WhisperTranscriber(self.model).transcript(path)
        except TranscriptionLimitError:
            raise MediaError('Transcript exceeds supported limits; choose shorter media.', 'too_large') from None

class Deadline(BaseException):
    pass

@contextlib.contextmanager
def quiet_sources():
    # Redirect file descriptors too: native ASR libraries bypass Python streams.
    sys.stdout.flush(); sys.stderr.flush()
    saved = [os.dup(1), os.dup(2)]
    try:
        with open(os.devnull, 'w') as sink:
            os.dup2(sink.fileno(), 1); os.dup2(sink.fileno(), 2)
            yield
    finally:
        os.dup2(saved[0], 1); os.dup2(saved[1], 2)
        for fd in saved: os.close(fd)

def main():
    p=argparse.ArgumentParser();p.add_argument('--request',required=True);p.add_argument('--output',required=True);p.add_argument('--runtime',required=True);a=p.parse_args()
    logging.disable(logging.CRITICAL)
    signal.signal(signal.SIGALRM,lambda *_: (_ for _ in ()).throw(Deadline()));signal.alarm(900)
    try:
        # Every writable tool cache/config goes in the private job cwd.
        for key in ('TMPDIR','TMP','TEMP','XDG_CACHE_HOME','XDG_CONFIG_HOME','HF_HOME'):os.environ[key]=str(Path.cwd())
        os.environ['HF_HUB_OFFLINE']='1';os.environ['HF_HUB_DISABLE_TELEMETRY']='1'
        request=Path(a.request)
        if request.stat().st_size>16384:raise MediaError('Media request exceeds 16 KiB.')
        with quiet_sources():
            payload=json.loads(request.read_text())
            if isinstance(payload,dict) and payload.get('kind')=='url':canonical_url(payload.get('value',''))
            result=process(payload,Backend(Path(a.runtime)))
        Path(a.output).write_text(json.dumps(result,ensure_ascii=False),encoding='utf-8')
        return 0
    except Deadline:
        Path(a.output).write_text(json.dumps({'error':'processing_failed'}))
        print('Media preparation timed out; choose shorter media.',file=sys.stderr)
    except MediaError as e:
        Path(a.output).write_text(json.dumps({'error':e.code}))
        print(str(e),file=sys.stderr)
    except Exception:
        Path(a.output).write_text(json.dumps({'error':'processing_failed'}))
        print('Media preparation failed. Check setup and public access, or choose a local audio/video file.',file=sys.stderr)
    return 1
if __name__=='__main__':sys.exit(main())
