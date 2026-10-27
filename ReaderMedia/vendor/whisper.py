# Adapted from BiliNote backend/app/transcriber/whisper.py; MIT, see LICENSE.
from .models import TranscriptResult, TranscriptSegment
from pathlib import Path

class TranscriptionLimitError(ValueError):
    """The transcript exceeds a supported text or segment bound."""


class WhisperTranscriber:
    def __init__(self, model_path):
        from faster_whisper import WhisperModel
        if not Path(model_path).is_dir():
            raise ValueError('Local model missing')
        self.model = WhisperModel(str(model_path), device='cpu', compute_type='int8', cpu_threads=4, local_files_only=True)

    def transcript(self, file_path):
        segments_raw, info = self.model.transcribe(str(file_path))
        segments = []
        text_bytes = 0
        for seg in segments_raw:
            text = seg.text.strip()
            text_bytes += len(text.encode('utf-8'))
            if len(segments) >= 20000 or text_bytes > 80000:
                raise TranscriptionLimitError('Transcript exceeds limits')
            segments.append(TranscriptSegment(start=seg.start, end=seg.end, text=text))
        return TranscriptResult(language=info.language, full_text='', segments=segments)
