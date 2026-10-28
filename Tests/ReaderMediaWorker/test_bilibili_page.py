import json, sys, unittest
from pathlib import Path
from unittest.mock import Mock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'ReaderMedia'))
import bilibili_page
import worker

URL = 'https://www.bilibili.com/video/BV1xx411c7mD?p=2'

def fixture():
    state = {'p': 2, 'error': {}, 'videoData': {
        'bvid': 'BV1xx411c7mD', 'cid': 202, 'duration': 90,
        'pages': [{'cid': 101, 'duration': 60}, {'cid': 202, 'duration': 30}],
        'rights': {'pay': 0, 'is_stein_gate': 0}}}
    play = {'code': 0, 'data': {'timelength': 29800, 'dash': {'audio': [{
        'baseUrl': 'https://audio.bilivideo.com/synthetic.m4s',
        'mimeType': 'audio/mp4', 'codecs': 'mp4a.40.2', 'bandwidth': 64000, 'id': 30216}]}}}
    return state, play

def html(state, play):
    return ('<script>window.__INITIAL_STATE__=' + json.dumps(state) + ';(function(){})()</script>'
            '<script>window.__playinfo__=' + json.dumps(play) + '</script>').encode()

def response(code, body=b''):
    result = Mock(status_code=code)
    result.iter_content.return_value = [body]
    return result

class BilibiliPageTests(unittest.TestCase):
    def test_selected_part_and_full_duration_bind_audio(self):
        result = bilibili_page.parse_audio_info(html(*fixture()), URL)
        self.assertEqual(result['id'], 'BV1xx411c7mD_p2')
        self.assertEqual(result['duration'], 30)
        self.assertEqual(result['formats'][0]['vcodec'], 'none')
        self.assertEqual(result['webpage_url'], URL)

    def test_audio_requests_full_range_with_existing_downloader(self):
        from yt_dlp import YoutubeDL
        info=bilibili_page.parse_audio_info(html(*fixture()),URL)
        with YoutubeDL({'format':'bestaudio[ext=m4a]/bestaudio/best','quiet':True,'no_warnings':True,'proxy':'','cachedir':False}) as downloader:
            selected=downloader.process_ie_result(info,download=False)
        self.assertEqual(selected['http_headers'].get('Range'),'bytes=0-')
        self.assertEqual(selected['duration'],30)

    def test_mismatch_and_preview_cannot_fall_back_to_another_part(self):
        mutations = [
            lambda s,p:s['videoData'].update(bvid='BV0000000000'),
            lambda s,p:s.update(p=1),
            lambda s,p:s['videoData'].update(cid=101),
            lambda s,p:p['data'].update(timelength=10000),
            lambda s,p:s['videoData'].update(is_upower_exclusive=True),
            lambda s,p:s['videoData']['rights'].update(pay=1),
            lambda s,p:s['videoData']['rights'].update(is_stein_gate=1),
            lambda s,p:s['videoData']['pages'][1].update(duration=None),
        ]
        for change in mutations:
            state,play=fixture(); change(state,play)
            with self.subTest(change=change),self.assertRaises(bilibili_page.PageMediaError) as error:
                bilibili_page.parse_audio_info(html(state,play),URL)
            self.assertEqual(error.exception.code,'access_unavailable')

    def test_unavailable_part_and_long_media_keep_typed_errors(self):
        state,play=fixture()
        with self.assertRaises(bilibili_page.PageMediaError) as error:
            bilibili_page.parse_audio_info(html(state,play),URL.replace('p=2','p=3'))
        self.assertEqual(error.exception.code,'invalid_input')
        state['videoData']['pages'][1]['duration']=7201
        with self.assertRaises(bilibili_page.PageMediaError) as error:
            bilibili_page.parse_audio_info(html(state,play),URL)
        self.assertEqual(error.exception.code,'too_long')

    def test_preview_marker_or_contradictory_dash_duration_is_rejected(self):
        for stream_duration,descriptions in [(5,[]),(30,['试看']),(5,['试看']),(float('nan'),[]),(True,[])]:
            state,play=fixture()
            play['data']['dash']['duration']=stream_duration
            play['data']['accept_description']=descriptions
            with self.subTest(duration=stream_duration,descriptions=descriptions),self.assertRaises(bilibili_page.PageMediaError) as error:
                bilibili_page.parse_audio_info(html(state,play),URL)
            self.assertEqual(error.exception.code,'access_unavailable')
        state,play=fixture();play['data']['dash']['duration']=30
        self.assertIsNotNone(bilibili_page.parse_audio_info(html(state,play),URL))

    def test_absent_or_unsafe_audio_never_executes_page_scripts(self):
        self.assertIsNone(bilibili_page.parse_audio_info(b'<script>throw new Error("not JSON")</script>',URL))
        for target in ['http://audio.bilivideo.com/a','https://127.0.0.1/a','file:///tmp/a','https://bilivideo.com.evil.invalid/a','https://name:secret@audio.bilivideo.com/a']:
            state,play=fixture();play['data']['dash']['audio'][0]['baseUrl']=target
            self.assertIsNone(bilibili_page.parse_audio_info(html(state,play),URL))

    def test_one_fresh_issued_session_retries_only_blocked_page(self):
        first=response(412)
        issued=response(200,json.dumps({'code':0,'data':{'b_3':'synthetic-three','b_4':'synthetic-four'}}).encode())
        page=response(200,html(*fixture()))
        session=Mock();session.get.side_effect=[first,issued,page]
        with patch('bilibili_page.requests.Session',return_value=session):
            result=bilibili_page.fetch_audio_info(URL)
        self.assertEqual(result['duration'],30)
        self.assertFalse(session.trust_env)
        self.assertEqual(session.cookies.set.call_count,2)
        calls=session.get.call_args_list
        self.assertIn('/zh-Hant/video/BV1xx411c7mD/?p=2',calls[0].args[0])
        self.assertTrue(calls[1].args[0].endswith('/x/frontend/finger/spi'))
        self.assertEqual(calls[0].args[0],calls[2].args[0])
        for call in calls:
            self.assertTrue(call.kwargs['stream']);self.assertFalse(call.kwargs['allow_redirects'])
            self.assertEqual(call.kwargs['timeout'],(8,15))
        for item in [first,issued,page]:item.close.assert_called_once()
        session.close.assert_called_once()

    def test_available_page_needs_no_session_bootstrap(self):
        page=response(200,html(*fixture()));session=Mock();session.get.return_value=page
        with patch('bilibili_page.requests.Session',return_value=session):
            self.assertIsNotNone(bilibili_page.fetch_audio_info(URL))
        session.get.assert_called_once();session.cookies.set.assert_not_called()

    def test_public_page_without_playback_gets_one_anonymous_bootstrap(self):
        state,play=fixture()
        first=response(200,html(state,{}))
        issued=response(200,json.dumps({'code':0,'data':{'b_3':'synthetic-three','b_4':'synthetic-four'}}).encode())
        page=response(200,html(state,play))
        session=Mock();session.get.side_effect=[first,issued,page]
        with patch('bilibili_page.requests.Session',return_value=session):
            result=bilibili_page.fetch_audio_info(URL)
        self.assertIsNotNone(result)
        self.assertEqual(session.get.call_count,3)
        for item in [first,issued,page]:item.close.assert_called_once()
        session.close.assert_called_once()

    def test_restricted_page_without_playback_is_not_retried(self):
        state,_=fixture();state['videoData']['is_upower_exclusive']=True
        page=response(200,html(state,{}));session=Mock();session.get.return_value=page
        with patch('bilibili_page.requests.Session',return_value=session),self.assertRaises(bilibili_page.PageMediaError):
            bilibili_page.fetch_audio_info(URL)
        session.get.assert_called_once();session.close.assert_called_once()

    def test_blocked_oversized_and_redirected_responses_close(self):
        for replies in [[response(412),response(412)],[response(302)],[response(200,b'x'*(2*1024*1024+1))]]:
            session=Mock();session.get.side_effect=replies
            with patch('bilibili_page.requests.Session',return_value=session):
                self.assertIsNone(bilibili_page.fetch_audio_info(URL))
            for item in replies:item.close.assert_called_once()
            session.close.assert_called_once()

    def test_worker_uses_public_audio_without_blocked_extractor(self):
        info=bilibili_page.parse_audio_info(html(*fixture()),URL)
        backend=object.__new__(worker.Backend);backend.js_runtime='/node';backend.ffmpeg='/ffmpeg'
        ydl=Mock();ydl.__enter__=Mock(return_value=ydl);ydl.__exit__=Mock(return_value=False)
        ydl.process_ie_result.return_value=info;ydl.prepare_filename.return_value='media.m4a'
        with patch('bilibili_page.fetch_audio_info',return_value=info),patch('yt_dlp.YoutubeDL',return_value=ydl),patch('worker.check_file'):
            backend.download(URL)
        ydl.process_ie_result.assert_called_once_with(info,download=True)
        ydl.extract_info.assert_not_called()

    def test_english_source_preserved_for_page_but_adapted_for_downloader(self):
        source=URL.replace('/video/', '/en/video/')
        backend=object.__new__(worker.Backend);backend.js_runtime='/node';backend.ffmpeg='/ffmpeg'
        ydl=Mock();ydl.__enter__=Mock(return_value=ydl);ydl.__exit__=Mock(return_value=False)
        ydl.extract_info.return_value={'id':'synthetic'};ydl.prepare_filename.return_value='media.m4a'
        with patch('bilibili_page.fetch_audio_info',return_value=None) as page,patch('yt_dlp.YoutubeDL',return_value=ydl),patch('worker.check_file'):
            backend.download(source)
        page.assert_called_once_with(source)
        ydl.extract_info.assert_called_once_with(URL,download=True)
