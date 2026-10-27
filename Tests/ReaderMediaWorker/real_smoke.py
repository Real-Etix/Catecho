"""Run only with a provisioned runtime; synthesized speech, no user media/network."""
import json,subprocess,sys,tempfile
from pathlib import Path
root=Path(__file__).resolve().parents[2];runtime=Path(sys.argv[1]).resolve()
with tempfile.TemporaryDirectory(prefix='catecho-asr-') as tmp:
 job=Path(tmp);audio=job/'synthetic.aiff'
 subprocess.run(['/usr/bin/say','-v','Samantha','-o',str(audio),'Binary search repeatedly divides a sorted list in half. This is a synthetic test of local speech transcription.'],check=True)
 request=job/'request.json';out=job/'transcript.json'
 request.write_text(json.dumps(dict(schemaVersion=1,kind='file',value=str(audio))))
 p=subprocess.run([str(runtime/'venv/bin/python3'),'-B',str(root/'ReaderMedia/worker.py'),'--request',str(request),'--output',str(out),'--runtime',str(runtime)],cwd=job,capture_output=True,text=True,timeout=180)
 assert p.returncode==0,(p.returncode,p.stderr)
 result=json.loads(out.read_text());assert result['method']=='whisper' and result['segments']
 assert result['sourceURL'] is None and result['title']=='Local media'
 assert 'binary' in ' '.join(s['text'] for s in result['segments']).lower(),result
 print('REAL ASR PASS: generated speech, local base model, worker CLI, timestamped plain JSON')
