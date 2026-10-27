import sys,tempfile,unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[2]/'ReaderMedia'))
import worker
from vendor import whisper

class TranscriptionLimitTests(unittest.TestCase):
 def test_vendor_large_synthetic_segment_has_typed_limit(self):
  transcriber=object.__new__(whisper.WhisperTranscriber)
  transcriber.model=SimpleNamespace(transcribe=lambda path:(iter([SimpleNamespace(start=0,end=1,text='x'*80001)]),SimpleNamespace(language='en')))
  with self.assertRaises(whisper.TranscriptionLimitError):transcriber.transcript('synthetic.wav')
 def test_worker_translates_vendor_limit_to_too_large(self):
  backend=object.__new__(worker.Backend);backend.ffmpeg='/ffmpeg';backend.model=Path('/synthetic/model')
  with tempfile.NamedTemporaryFile() as media,patch('worker.subprocess.run',return_value=SimpleNamespace(stdout=b'{"format":{"duration":"1"}}')),patch.object(whisper,'WhisperTranscriber') as engine:
   engine.return_value.transcript.side_effect=whisper.TranscriptionLimitError('limit')
   with self.assertRaises(worker.MediaError) as error:backend.transcribe(Path(media.name))
   self.assertEqual(error.exception.code,'too_large')
