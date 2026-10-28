import unittest, sys, tempfile
from pathlib import Path
from types import SimpleNamespace
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'ReaderMedia'))
import worker

class WorkerTests(unittest.TestCase):
 def test_modern_snippet(self):
  from vendor.youtube_subtitle import normalize_snippet
  self.assertEqual(normalize_snippet(SimpleNamespace(text='二分查找',start=12.5,duration=3.0)).__dict__,dict(start=12.5,end=15.5,text='二分查找'))
 def test_caption_preference_and_fallback(self):
  calls=[]
  class Backend:
   def captions(self,url): return result if use_caption else None
   def download(self,url): calls.append('download'); return Path('audio'), 'Video'
   def transcribe(self,path): calls.append('whisper'); return result
  result=SimpleNamespace(language='zh',segments=[SimpleNamespace(start=0,end=1,text='hello')])
  for use_caption in [True,False]:
   calls.clear(); out=worker.process(dict(schemaVersion=1,kind='url',value='https://youtu.be/abcdefghijk'),Backend())
   self.assertEqual(calls,[] if use_caption else ['download','whisper'])
   self.assertEqual(out['method'],'captions' if use_caption else 'whisper')
 def test_reused_fetcher_modern_api(self):
  from vendor.youtube_subtitle import YouTubeSubtitleFetcher
  track=SimpleNamespace(language_code='zh',language='Chinese',is_generated=False,fetch=lambda:[SimpleNamespace(text='二分查找',start=12.5,duration=3.0)])
  class Tracks(list):
   def find_manually_created_transcript(self,langs):return self[0]
  api=SimpleNamespace(list=lambda video:Tracks([track]))
  result=YouTubeSubtitleFetcher(api).fetch_subtitles('abcdefghijk')
  self.assertEqual(worker.validate_segments(result.segments),[dict(start=12.5,end=15.5,text='二分查找')])
 def test_bad_segments(self):
  for segments in [[],[dict(start=-1,end=2,text='x')],[dict(start=0,end=7201,text='x')],[dict(start=0,end=1,text='')],[dict(start=0,end=float('nan'),text='x')],[dict(start=0,end=1,text='x'*80001)]]:
   with self.assertRaises(worker.MediaError): worker.validate_segments(segments)
 def test_urls(self):
  for url in ['http://youtube.com/watch?v=abcdefghijk','https://youtube.com/playlist?list=x','https://youtube.com.evil/watch?v=abcdefghijk','https://b23.tv/x','https://youtube.com/watch?v=abcdefghijk&list=x']:
   with self.assertRaises(worker.MediaError): worker.canonical_url(url)
  self.assertEqual(worker.canonical_url('https://youtu.be/abcdefghijk?t=2'),'https://www.youtube.com/watch?v=abcdefghijk')
 def test_english_bilibili_preserves_source_and_part(self):
  self.assertEqual(worker.canonical_url('https://www.bilibili.com/en/video/BV1xx411c7mD/?p=2&spm_id_from=synthetic'), 'https://www.bilibili.com/en/video/BV1xx411c7mD?p=2')
  for path in ['arbitrary', 'en/extra']:
   with self.assertRaises(worker.MediaError): worker.canonical_url('https://www.bilibili.com/'+path+'/video/BV1xx411c7mD')
 def test_oversized_local_before_backend(self):
  with tempfile.TemporaryDirectory() as d:
   p=Path(d)/'a.wav'
   with p.open('wb') as f: f.truncate(512*1024*1024+1)
   with self.assertRaises(worker.MediaError):worker.process(dict(schemaVersion=1,kind='file',value=str(p)),object())
if __name__=='__main__': unittest.main()
