import unittest,sys
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch,Mock
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'ReaderMedia'))

class TransportTests(unittest.TestCase):
 def test_youtube_post_timeout_cap_and_close(self):
  import requests
  from vendor.youtube_subtitle import YouTubeSubtitleFetcher
  with patch('youtube_transcript_api.YouTubeTranscriptApi') as api:
   YouTubeSubtitleFetcher()
  session=api.call_args.kwargs['http_client']
  response=Mock();response.iter_content.return_value=iter([b'x'*(8*1024*1024+1)])
  with patch.object(requests.Session,'request',return_value=response) as request:
   with self.assertRaises(ValueError):session.post('https://www.youtube.com/youtubei/v1/player',json={})
   self.assertEqual(request.call_args.kwargs['timeout'],15)
   self.assertTrue(request.call_args.kwargs['stream'])
  response.close.assert_called_once()
 def test_bilibili_explicit_missing_part_never_first(self):
  from vendor.bilibili_subtitle import BilibiliSubtitleFetcher, InvalidPartError
  with patch('vendor.bilibili_subtitle.bounded_get',return_value=SimpleNamespace(json=lambda:{'code':0,'data':{'pages':[{'cid':1},{'cid':2}]}})):
   with self.assertRaises(InvalidPartError):BilibiliSubtitleFetcher()._get_cid('BV1234567890',3)
 def test_bilibili_closes_response_and_session_on_failure(self):
  from vendor.bilibili_subtitle import bounded_get
  for failure in ['status','stream','size']:
   response=Mock()
   if failure=='status':response.raise_for_status.side_effect=ValueError('status')
   elif failure=='stream':response.iter_content.side_effect=ValueError('stream')
   else:response.iter_content.return_value=[b'x'*(1024*1024+1)]
   session=Mock();session.get.return_value=response
   with patch('vendor.bilibili_subtitle.requests.Session',return_value=session):
    with self.assertRaises(ValueError):bounded_get('https://api.bilibili.com/test')
   response.close.assert_called_once();session.close.assert_called_once()
