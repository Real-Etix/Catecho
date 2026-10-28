import importlib.util
import io
import json
import os
from pathlib import Path
import sys
import struct
import tempfile
import unittest
import uuid

sys.path.insert(0, str(Path(__file__).parents[1]))
import video_jobs
import native_host

SOURCE = 'https://www.youtube.com/watch?v=abcdefghijk'

class VideoTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.job = str(uuid.uuid4())
        self.directory = self.root / self.job
        self.directory.mkdir(mode=0o700)
        self.request = dict(schemaVersion=1, jobID=self.job, sourceURL=SOURCE, createdAt=1000, expiresAt=1180)
        self.write('request.json', self.request)
        self.sessions = []
    def tearDown(self):
        for session in self.sessions: session.close()
        self.tmp.cleanup()
    def write(self, name, value):
        path = self.directory / name
        path.write_text(json.dumps(value)); path.chmod(0o600)
    def session(self):
        result = video_jobs.VideoJobSession(self.root, clock=lambda:1001)
        self.sessions.append(result)
        return result
    def message(self, session, operation, **kwargs):
        return session.handle(dict(type='video-job', operation=operation, jobID=self.job, **kwargs))
    def transcript(self, **changes):
        return dict(schemaVersion=1, title='Synthetic', sourceURL=SOURCE, language='zh', method='captions',
                    segments=[dict(start=0,end=2,text='合成内容')]) | changes
    def test_claim_status_complete_closed(self):
        session = self.session()
        claim = self.message(session, 'claim')
        self.assertEqual(claim, dict(ok=True, operation='claim', request=self.request))
        self.assertEqual(self.message(session,'status'), dict(ok=True, operation='status', cancelled=False))
        self.assertTrue(self.message(session,'complete', transcript=self.transcript(),duration=5)['ok'])
        response = json.loads((self.directory/'response.json').read_text())
        self.assertEqual(response, dict(ok=True,transcript=self.transcript(),duration=5))
        self.assertEqual((self.directory/'response.json').stat().st_mode & 0o777, 0o600)
        self.assertTrue(self.message(session,'closed')['ok'])
        self.assertEqual(json.loads((self.directory/'closed.json').read_text()), {'ok':True})
    def test_english_bilibili_claim_and_source_validation(self):
        source = 'https://www.bilibili.com/en/video/BV1xx411c7mD?p=2'
        self.request['sourceURL'] = source
        self.write('request.json', self.request)
        session = self.session()
        self.assertTrue(self.message(session, 'claim')['ok'])
        self.assertFalse(self.message(session, 'complete', transcript=self.transcript(sourceURL=source.replace('?p=2','')), duration=5)['ok'])
        self.assertTrue(self.message(session, 'complete', transcript=self.transcript(sourceURL=source), duration=5)['ok'])
    def test_unclaimed_duplicate_other_connection_and_traversal(self):
        first, second = self.session(), self.session()
        self.assertFalse(self.message(first,'status')['ok'])
        self.assertTrue(self.message(first,'claim')['ok'])
        self.assertFalse(self.message(first,'claim')['ok'])
        self.assertFalse(self.message(second,'claim')['ok'])
        self.assertFalse(second.handle(dict(type='video-job', operation='claim',jobID='../x'))['ok'])
    def test_cancel_prevents_complete_and_closed_still_acknowledges(self):
        session = self.session(); self.message(session,'claim'); self.write('cancel.json', {'ok':True})
        self.assertTrue(self.message(session,'status')['cancelled'])
        self.assertFalse(self.message(session,'complete',transcript=self.transcript(),duration=5)['ok'])
        self.assertFalse((self.directory/'response.json').exists())
        self.assertTrue(self.message(session,'closed')['ok'])
    def test_disconnect_writes_sanitized_failure_and_releases_claim(self):
        session = self.session(); self.message(session,'claim'); session.close()
        self.assertEqual(json.loads((self.directory/'response.json').read_text()),dict(ok=False,error='chrome_failed'))
        self.assertTrue(self.message(self.session(),'claim')['ok'])
    def test_expiry_future_and_lifetime_rejected(self):
        for changes in [dict(expiresAt=1000),dict(createdAt=1007),dict(expiresAt=1181),dict(createdAt=True)]:
            self.write('request.json', {**self.request,**changes})
            self.assertFalse(self.message(self.session(),'claim')['ok'])
    def test_symlink_hardlink_permissions_and_oversize_rejected(self):
        request = self.directory/'request.json'
        for mode in ['symlink','hardlink','public','oversize']:
            request.unlink(missing_ok=True)
            target = self.root/('target-'+mode); target.write_text(json.dumps(self.request)); target.chmod(0o600)
            if mode=='symlink': request.symlink_to(target)
            elif mode=='hardlink': os.link(target,request)
            elif mode=='public': request.write_text(json.dumps(self.request)); request.chmod(0o644)
            else: request.write_bytes(b'x'*4097); request.chmod(0o600)
            self.assertFalse(self.message(self.session(),'claim')['ok'])
    def test_transcript_source_duration_method_and_limits(self):
        session = self.session(); self.message(session,'claim')
        bad = [(self.transcript(sourceURL=SOURCE+'x'),5),(self.transcript(method='whisper'),5),
               (self.transcript(),7201),(self.transcript(),1),(self.transcript(),True),
               (self.transcript(segments=[]),5),(self.transcript(segments=[dict(start=0,end=2,text='x'*80001)]),5),
               (self.transcript(segments=[dict(start=2,end=3,text='x'),dict(start=0,end=1,text='y')]),5)]
        for transcript,duration in bad:
            self.assertFalse(self.message(session,'complete',transcript=transcript,duration=duration)['ok'])
        self.assertFalse((self.directory/'response.json').exists())
        self.assertFalse(self.message(session,'fail',error='untrusted secret text')['ok'])
        self.assertTrue(self.message(session,'fail',error='chrome_no_captions')['ok'])
    def test_removed_request_means_cancelled_and_unsafe_response_not_overwritten(self):
        session=self.session(); self.message(session,'claim'); (self.directory/'request.json').unlink()
        self.assertTrue(self.message(session,'status')['cancelled'])
        self.write('request.json',self.request)
        target=self.root/'keep'; target.write_text('untouched')
        (self.directory/'response.json').symlink_to(target)
        self.assertFalse(self.message(session,'complete',transcript=self.transcript(),duration=5)['ok'])
        self.assertEqual(target.read_text(),'untouched')
    def test_malformed_messages_and_huge_numbers_are_sanitized(self):
        session=self.session()
        self.assertEqual(session.handle([]),dict(ok=False,operation=None,error='chrome_failed'))
        self.write('request.json',{**self.request,'createdAt':10**1000})
        self.assertFalse(self.message(session,'claim')['ok'])
    def test_legacy_framing_limit_includes_json_whitespace(self):
        payload=json.dumps(dict(schemaVersion=1,kind='page',title='Fixture',text='Synthetic')).encode()+b' '*270000
        source=io.BytesIO(struct.pack('<I',len(payload))+payload); output=io.BytesIO()
        calls=[]
        native_host.serve(source,output,self.root,self.root/'inbox',Path('/fixture.app'),lambda _:calls.append(True))
        self.assertEqual(calls,[])
        output.seek(0);self.assertFalse(native_host.read_message(output)['ok'])

    def test_invalid_persistent_json_returns_sanitized_operation_error(self):
        source=io.BytesIO();output=io.BytesIO()
        native_host.write_message(source,dict(type='video-job',operation='claim',jobID=self.job))
        source.write(struct.pack('<I',2)+b'!!');source.seek(0)
        native_host.serve(source,output,self.root,self.root/'inbox',Path('/fixture.app'),lambda _:None,clock=lambda:1001)
        output.seek(0);self.assertTrue(native_host.read_message(output)['ok'])
        self.assertEqual(native_host.read_message(output),dict(ok=False,operation=None,error='chrome_failed'))

    def test_persistent_video_frames_and_legacy_limit(self):
        source=io.BytesIO(); output=io.BytesIO()
        for operation in ['claim','status','closed']:
            native_host.write_message(source,dict(type='video-job',operation=operation,jobID=self.job))
        source.seek(0)
        native_host.serve(source,output,self.root,self.root/'inbox',Path('/fixture.app'),lambda _:self.fail('Video launched app'),clock=lambda:1001)
        output.seek(0)
        for operation in ['claim','status','closed']:
            self.assertEqual(native_host.read_message(output)['operation'],operation)
        payload=dict(schemaVersion=1,kind='page',title='x'*270000,text='x')
        source=io.BytesIO();native_host.write_message(source,payload);source.seek(0);output=io.BytesIO()
        native_host.serve(source,output,self.root,self.root/'inbox',Path('/fixture.app'),lambda _:None)
        output.seek(0); self.assertFalse(native_host.read_message(output)['ok'])

if __name__ == '__main__': unittest.main()
