import json, sys, unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch
sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'ReaderMedia'))
import worker

VIDEO = 'abcdefghijk'
URL = 'https://www.youtube.com/watch?v=' + VIDEO

class CaptionAccessTests(unittest.TestCase):
    def backend(self):
        backend = object.__new__(worker.Backend)
        backend.js_runtime = '/node'
        return backend

    def result(self, video=VIDEO, duration=60):
        return SimpleNamespace(language='en', segments=[dict(start=0, end=1, text='Example.')], raw={'video_id': video, 'duration': duration})

    def test_working_captions_do_not_depend_on_downloader_metadata(self):
        result = self.result()
        with patch('vendor.youtube_subtitle.YouTubeSubtitleFetcher.fetch_subtitles', return_value=result), patch('yt_dlp.YoutubeDL', side_effect=RuntimeError('blocked downloader')) as downloader:
            self.assertIs(self.backend().captions(URL), result)
            downloader.assert_not_called()

    def test_caption_identity_and_duration_remain_required(self):
        for video, duration, code in [('different00', 60, 'access_unavailable'), (VIDEO, None, 'access_unavailable'), (VIDEO, 0, 'access_unavailable'), (VIDEO, -1, 'access_unavailable'), (VIDEO, '7201', 'access_unavailable'), (VIDEO, float('nan'), 'access_unavailable'), (VIDEO, True, 'access_unavailable'), (VIDEO, 7201, 'too_long')]:
            with self.subTest(video=video, duration=duration), patch('vendor.youtube_subtitle.YouTubeSubtitleFetcher.fetch_subtitles', return_value=self.result(video, duration)), patch('yt_dlp.YoutubeDL', side_effect=RuntimeError('blocked')):
                with self.assertRaises(worker.MediaError) as error:
                    self.backend().captions(URL)
                self.assertEqual(error.exception.code, code)

    def test_public_player_metadata_is_captured_with_subtitles(self):
        import requests
        from vendor.youtube_subtitle import YouTubeSubtitleFetcher
        track = SimpleNamespace(language_code='en', language='English', is_generated=False, fetch=lambda: [SimpleNamespace(start=1, duration=2, text='Example.')])
        class Tracks(list):
            def find_manually_created_transcript(self, langs): return self[0]
        with patch('youtube_transcript_api.YouTubeTranscriptApi') as factory:
            fetcher = YouTubeSubtitleFetcher()
        session = factory.call_args.kwargs['http_client']
        response = Mock()
        response.iter_content.return_value = [json.dumps({'videoDetails': {'videoId': VIDEO, 'lengthSeconds': '60'}, 'playabilityStatus': {'status': 'OK'}}).encode()]
        def listed(video):
            session.post('https://www.youtube.com/youtubei/v1/player?key=public', json={'videoId': video})
            return Tracks([track])
        fetcher._api.list.side_effect = listed
        with patch.object(requests.Session, 'request', return_value=response):
            result = fetcher.fetch_subtitles(VIDEO)
        self.assertEqual(result.raw['video_id'], VIDEO)
        self.assertEqual(result.raw['duration'], 60)
        response.close.assert_called_once()
        # The next call must not inherit old player metadata.
        fetcher._api.list.side_effect = lambda _: Tracks([track])
        again = fetcher.fetch_subtitles('00000000000')
        self.assertIsNone(again.raw.get('duration'))

    def test_bilibili_captions_are_independent_and_part_bound(self):
        url = 'https://www.bilibili.com/video/BV1xx411c7mD?p=2'
        result = self.result('BV1xx411c7mD'); result.raw['p'] = 2
        with patch('vendor.bilibili_subtitle.BilibiliSubtitleFetcher.fetch_subtitles', return_value=result), patch('yt_dlp.YoutubeDL', side_effect=RuntimeError('HTML 412')) as downloader:
            self.assertIs(self.backend().captions(url), result)
            downloader.assert_not_called()
            result.raw['p'] = 1
            with self.assertRaises(worker.MediaError): self.backend().captions(url)

    def test_bilibili_caption_restriction_allows_independent_download(self):
        response = Mock(status_code=412)
        session = Mock(); session.get.return_value = response
        backend = self.backend()
        result = self.result('BV1xx411c7mD')
        with patch('vendor.bilibili_subtitle.requests.Session', return_value=session), patch.object(backend, 'download', return_value=(Path('synthetic.m4a'), 'Video')) as download, patch.object(backend, 'transcribe', return_value=result) as transcribe:
            output = worker.process({'schemaVersion': 1, 'kind': 'url', 'value': 'https://www.bilibili.com/video/BV1xx411c7mD'}, backend)
            self.assertEqual(output['method'], 'whisper')
            download.assert_called_once(); transcribe.assert_called_once()
        response.close.assert_called_once(); session.close.assert_called_once()

    def test_bilibili_duration_comes_from_selected_part(self):
        from vendor.bilibili_subtitle import BilibiliSubtitleFetcher
        detail = {'code': 0, 'data': {'bvid': 'BV1xx411c7mD', 'duration': 100, 'pages': [{'cid': 1, 'duration': 80}, {'cid': 2, 'duration': 20}]}}
        fetcher = BilibiliSubtitleFetcher()
        with patch('vendor.bilibili_subtitle.bounded_get', return_value=SimpleNamespace(json=lambda: detail)), patch.object(fetcher, '_list_subtitles', return_value=[{'lan': 'zh', 'subtitle_url': 'https://example.invalid/captions'}]), patch.object(fetcher, '_fetch_body', return_value=[{'from': 0, 'to': 1, 'content': 'Example.'}]):
            result = fetcher.fetch_subtitles('https://www.bilibili.com/video/BV1xx411c7mD?p=2')
        self.assertEqual(result.raw['video_id'], 'BV1xx411c7mD')
        self.assertEqual(result.raw['duration'], 20)
        self.assertEqual(result.raw['p'], 2)

    def test_localized_bilibili_link_preserves_source_and_part(self):
        self.assertEqual(worker.canonical_url('https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU/?p=2&share=x'), 'https://www.bilibili.com/zh-Hant/video/BV1BM411G7TU?p=2')
        with self.assertRaises(worker.MediaError):
            worker.canonical_url('https://www.bilibili.com/arbitrary/video/BV1BM411G7TU')
