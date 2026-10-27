import json, os, subprocess, sys, tempfile, unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'ReaderMedia'))
import worker

class BoundaryTests(unittest.TestCase):
 def test_download_limits_and_anonymous_options(self):
  captured={}
  class YDL:
   def __init__(self,opts):captured.update(opts)
   def __enter__(self):return self
   def __exit__(self,*args):pass
   def extract_info(self,*args,**kwargs):raise RuntimeError('synthetic')
  backend=object.__new__(worker.Backend);backend.ffmpeg='/fake/ffmpeg'
  with patch.dict(sys.modules,{'yt_dlp':SimpleNamespace(YoutubeDL=YDL)}):
   with self.assertRaises(RuntimeError):backend.download('https://www.youtube.com/watch?v=abcdefghijk')
  self.assertTrue(captured['noplaylist']);self.assertFalse(captured['cachedir'])
  self.assertNotIn('cookiesfrombrowser',captured);self.assertNotIn('cookiefile',captured)
  self.assertIsNotNone(captured['match_filter']({'duration':7201}))
  self.assertIsNotNone(captured['match_filter']({'duration':3,'filesize':worker.MAX_MEDIA+1}))
  self.assertIsNone(captured['match_filter']({'duration':3,'filesize':100}))
  with self.assertRaises(worker.MediaError):captured['progress_hooks'][0]({'downloaded_bytes':worker.MAX_MEDIA+1})
 def test_cli_failure_is_short_and_typed(self):
  root=Path(worker.__file__).resolve()
  with tempfile.TemporaryDirectory() as tmp:
   path=Path(tmp);request=path/'request.json';out=path/'out.json'
   request.write_text(json.dumps(dict(schemaVersion=1,kind='url',value='https://evil.example/secret')))
   result=subprocess.run([sys.executable,'-B',str(root),'--request',str(request),'--output',str(out),'--runtime',str(path/'runtime')],cwd=tmp,capture_output=True,text=True)
   self.assertNotEqual(result.returncode,0);self.assertEqual(json.loads(out.read_text()),{'error':'invalid_input'})
   self.assertNotIn('secret',result.stderr);self.assertEqual(result.stdout,'')
 def test_duration_before_asr(self):
  backend=object.__new__(worker.Backend);backend.ffmpeg='/ffmpeg'
  with tempfile.NamedTemporaryFile() as media:
   with patch('worker.subprocess.run',return_value=SimpleNamespace(stdout=b'{"format":{"duration":"7201"}}')):
    with self.assertRaises(worker.MediaError) as error:backend.transcribe(Path(media.name))
   self.assertEqual(error.exception.code,'too_long')
 def test_caption_metadata_rejects_long_video_before_fetch(self):
  class YDL:
   def __init__(self,opts):self.opts=opts
   def __enter__(self):return self
   def __exit__(self,*args):pass
   def extract_info(self,*args,**kwargs):return {'duration':7201}
  backend=object.__new__(worker.Backend)
  with patch.dict(sys.modules,{'yt_dlp':SimpleNamespace(YoutubeDL=YDL)}):
   with self.assertRaises(worker.MediaError) as error:backend.captions('https://www.youtube.com/watch?v=abcdefghijk')
  self.assertEqual(error.exception.code,'too_long')
