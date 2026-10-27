"""Bounded public-page audio fallback; no browser state or JavaScript execution."""
import json
import math
import re
from urllib.parse import parse_qs, urlparse

import requests

MAX_PAGE = 2 * 1024 * 1024
UA = ('Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36')


class PageMediaError(Exception):
    def __init__(self, message, code='access_unavailable'):
        super().__init__(message)
        self.code = code


def _embedded_json(page, variable):
    match = re.search(r'window\.' + re.escape(variable) + r'\s*=\s*', page)
    if not match:
        return None
    try:
        result, _ = json.JSONDecoder().raw_decode(page[match.end():])
        return result if isinstance(result, dict) else None
    except ValueError:
        return None


def _positive_number(value):
    return (not isinstance(value, bool) and isinstance(value, (int, float))
            and math.isfinite(value) and value > 0)


def _audio_url(value):
    if not isinstance(value, str):
        return None
    try:
        parsed = urlparse(value)
        host = parsed.hostname or ''
        domains = ('bilivideo.com', 'bilivideo.cn', 'akamaized.net', 'hdslb.com')
        if (parsed.scheme == 'https' and not parsed.username and not parsed.password
                and parsed.port in (None, 443)
                and any(host == domain or host.endswith('.' + domain) for domain in domains)):
            return value
    except ValueError:
        pass
    return None


def parse_audio_info(body, source_url):
    """Bind public audio to the requested BV, selected part, CID and full duration."""
    page = body.decode('utf-8', errors='replace')
    state = _embedded_json(page, '__INITIAL_STATE__')
    playback = _embedded_json(page, '__playinfo__')
    if not state:
        return None
    details = state.get('videoData')
    if not isinstance(details, dict):
        return None
    parsed = urlparse(source_url)
    identity = parsed.path.rstrip('/').split('/')[-1]
    part = int(parse_qs(parsed.query).get('p', ['1'])[0])
    pages = details.get('pages')
    if not isinstance(pages, list) or not pages:
        raise PageMediaError('Public video parts could not be verified.')
    if not 1 <= part <= len(pages):
        raise PageMediaError('The requested Bilibili video part does not exist.', 'invalid_input')
    selected = pages[part - 1]
    if (not isinstance(selected, dict) or details.get('bvid') != identity
            or type(state.get('p')) is not int or state['p'] != part
            or type(selected.get('cid')) is not int or selected['cid'] <= 0
            or details.get('cid') != selected['cid']):
        raise PageMediaError('Public video identity or selected part could not be verified.')
    rights = details.get('rights') or {}
    if (state.get('error') or details.get('is_upower_exclusive')
            or rights.get('pay') or rights.get('is_stein_gate')):
        raise PageMediaError('This video requires access or playback not supported by the public reader.')
    duration = selected.get('duration')
    if not _positive_number(duration):
        raise PageMediaError('Public video duration could not be verified.')
    if duration > 7200:
        raise PageMediaError('Video exceeds two hours; choose shorter media.', 'too_long')
    if not playback or playback.get('code') != 0 or not isinstance(playback.get('data'), dict):
        return None
    play = playback['data']
    playback_ms = play.get('timelength')
    if not _positive_number(playback_ms) or abs(playback_ms / 1000 - duration) > 2:
        raise PageMediaError('Full audio duration could not be verified; previews are not summarized.')
    formats = []
    dash = play.get('dash') or {}
    descriptions = play.get('accept_description') or []
    stream_duration = dash.get('duration')
    if (any(isinstance(value, str) and '试看' in value for value in descriptions)
            or ('duration' in dash and (not _positive_number(stream_duration)
                                       or abs(stream_duration - duration) > 2))):
        raise PageMediaError('Full audio duration could not be verified; previews are not summarized.')
    for audio in dash.get('audio') or []:
        if not isinstance(audio, dict):
            continue
        url = _audio_url(audio.get('baseUrl') or audio.get('base_url'))
        if not url or (audio.get('mimeType') or audio.get('mime_type')) != 'audio/mp4':
            continue
        formats.append({'url': url, 'ext': 'm4a', 'vcodec': 'none',
                        'format_id': str(audio.get('id', len(formats))),
                        # This public CDN rejects plain GET with HTTP567 but
                        # serves the same audio via an ordinary HTTP range.
                        'http_headers': {'Referer': 'https://www.bilibili.com/',
                                         'User-Agent': UA, 'Range': 'bytes=0-'}})
    if not formats:
        return None
    return {'id': f'{identity}_p{part}', 'title': 'Video', 'duration': duration,
            'webpage_url': source_url, 'extractor': 'bilibili_public_page',
            'extractor_key': 'BilibiliPublicPage', 'formats': formats}


def _read(session, url):
    response = None
    try:
        response = session.get(url, stream=True, timeout=(8, 15), allow_redirects=False)
        if response.status_code != 200:
            return response.status_code, b''
        content = bytearray()
        for chunk in response.iter_content(65536):
            content.extend(chunk)
            if len(content) > MAX_PAGE:
                return 0, b''
        return 200, bytes(content)
    finally:
        if response is not None:
            response.close()


def fetch_audio_info(source_url):
    parsed = urlparse(source_url)
    identity = parsed.path.rstrip('/').split('/')[-1]
    part = int(parse_qs(parsed.query).get('p', ['1'])[0])
    page_url = f'https://www.bilibili.com/zh-Hant/video/{identity}/'
    if part != 1:
        page_url += f'?p={part}'
    session = requests.Session()
    session.trust_env = False
    session.headers.update({'User-Agent': UA, 'Referer': 'https://www.bilibili.com/'})
    try:
        status, body = _read(session, page_url)
        if status == 200:
            info = parse_audio_info(body, source_url)
            if info is not None:
                return info
        # A public page can be HTTP200 yet omit playback until an anonymous
        # session is issued. This is the same one-time bootstrap as HTTP412.
        if status in (200, 412):
            status, issued = _read(session, 'https://api.bilibili.com/x/frontend/finger/spi')
            if status != 200:
                return None
            payload = json.loads(issued)
            data = payload.get('data') or {}
            if payload.get('code') != 0 or not isinstance(data, dict):
                return None
            count = 0
            for field, name in [('b_3', 'buvid3'), ('b_4', 'buvid4')]:
                value = data.get(field)
                if isinstance(value, str) and 0 < len(value) <= 256 and all(32 < ord(c) < 127 for c in value):
                    session.cookies.set(name, value, domain='.bilibili.com', path='/')
                    count += 1
            if not count:
                return None
            status, body = _read(session, page_url)
        return parse_audio_info(body, source_url) if status == 200 else None
    except (requests.RequestException, ValueError, TypeError, AttributeError):
        return None
    finally:
        session.close()
