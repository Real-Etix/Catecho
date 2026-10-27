"""
通过 youtube-transcript-api 获取 YouTube 字幕。
优先人工字幕，其次自动生成字幕。不依赖 yt_dlp，无需下载任何文件。
"""

from typing import Optional, List
import json
from urllib.parse import urlparse



from .models import TranscriptResult, TranscriptSegment

from logging import getLogger as get_logger

logger = get_logger(__name__)


class YouTubeSubtitleFetcher:
    """通过 youtube-transcript-api 获取 YouTube 字幕。"""

    def __init__(self, api=None):
        self._player_metadata = {}
        metadata = self._player_metadata
        if api is None:
            from youtube_transcript_api import YouTubeTranscriptApi
            import requests
            class BoundedSession(requests.Session):
                def request(self, method, url, **kwargs):
                    # Both watch-page GET and Innertube POST share these limits.
                    kwargs["timeout"] = 15
                    kwargs["stream"] = True
                    response = super().request(method, url, **kwargs)
                    try:
                        response.raise_for_status()
                        content = bytearray()
                        for chunk in response.iter_content(65536):
                            content.extend(chunk)
                            if len(content) > 8 * 1024 * 1024:
                                raise ValueError("Caption transport response exceeds limit")
                        response._content = bytes(content)
                        response._content_consumed = True
                        parsed = urlparse(url)
                        if method.upper() == "POST" and parsed.scheme == "https" and parsed.hostname == "www.youtube.com" and parsed.path == "/youtubei/v1/player":
                            # Public player fields from the same request that supplies captions.
                            # Retain no account, token, cookie or arbitrary response data.
                            data = json.loads(content)
                            details = data.get("videoDetails") or {}
                            if (data.get("playabilityStatus") or {}).get("status") == "OK":
                                duration = details.get("lengthSeconds")
                                metadata.update(video_id=details.get("videoId"),
                                                duration=int(duration) if isinstance(duration, str) and duration.isascii() and duration.isdigit() else None)
                        return response
                    finally:
                        response.close()
            session = BoundedSession()
            session.trust_env = False
            api = YouTubeTranscriptApi(http_client=session)
        self._api = api

    def fetch_subtitles(
        self,
        video_id: str,
        langs: Optional[List[str]] = None,
    ) -> Optional[TranscriptResult]:
        if langs is None:
            langs = ["zh-Hans", "zh", "zh-CN", "zh-TW", "en", "en-US", "ja"]

        self._player_metadata.clear()
        try:
            # 1. 列出所有可用字幕
            transcript_list = self._api.list(video_id)

            available = []
            for t in transcript_list:
                available.append(
                    f"{t.language_code}({'auto' if t.is_generated else 'manual'})"
                )
            logger.info(f"可用字幕轨道: {', '.join(available)}")

            # 2. 按优先级查找：先人工字幕，再自动字幕
            transcript = None
            try:
                transcript = transcript_list.find_manually_created_transcript(langs)
                logger.info(f"选中人工字幕: {transcript.language_code} ({transcript.language})")
            except Exception:
                try:
                    transcript = transcript_list.find_generated_transcript(langs)
                    logger.info(f"选中自动字幕: {transcript.language_code} ({transcript.language})")
                except Exception:
                    # 都没匹配，取第一个可用的
                    for t in transcript_list:
                        transcript = t
                        source = "auto" if t.is_generated else "manual"
                        logger.info(f"使用首个可用字幕: {t.language_code} ({source})")
                        break

            if not transcript:
                logger.info(f"YouTube 视频 {video_id} 没有任何可用字幕")
                return None

            # 3. 获取字幕内容
            fetched = transcript.fetch()
            segments = []
            for snippet in fetched:
                segments.append(normalize_snippet(snippet))

            if not segments:
                logger.warning(f"YouTube 字幕内容为空: {video_id}")
                return None

            full_text = " ".join(seg.text for seg in segments)
            logger.info(f"成功获取 YouTube 字幕，共 {len(segments)} 段")

            return TranscriptResult(
                language=transcript.language_code,
                full_text=full_text,
                segments=segments,
                raw={
                    "source": "youtube_transcript_api",
                    "video_id": self._player_metadata.get("video_id"),
                    "duration": self._player_metadata.get("duration"),
                    "language": transcript.language,
                    "language_code": transcript.language_code,
                    "is_generated": transcript.is_generated,
                },
            )

        except Exception as e:
            logger.warning(f"YouTube 字幕获取失败: {e}")
            return None

def normalize_snippet(snippet):
    get = snippet.get if isinstance(snippet, dict) else lambda key, default: getattr(snippet, key, default)
    start = float(get("start", 0))
    return TranscriptSegment(start=start, end=start + float(get("duration", 0)), text=get("text", "").strip())
