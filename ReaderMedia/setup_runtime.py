"""Explicit setup is the only place permitted to fetch the multilingual base model."""
import json,sys
from pathlib import Path
from huggingface_hub import snapshot_download
from faster_whisper import WhisperModel
runtime=Path(sys.argv[1]); target=runtime/'models'/'base'
snapshot_download('Systran/faster-whisper-base',revision='ebe41f70d5b6dfa9166e2c581c45c9c0cfc57b66',local_dir=target,allow_patterns=['config.json','model.bin','tokenizer.json','vocabulary.*'])
WhisperModel(str(target),device='cpu',compute_type='int8',local_files_only=True)
(runtime/'config.json').write_text(json.dumps(dict(schemaVersion=1,model='base',modelPath=str(target),ffmpegPath=sys.argv[2]),indent=2)+'\n')
print('Catecho media runtime ready.')
