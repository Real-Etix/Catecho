"""Private, bounded Chrome caption jobs. No browser profile or network access."""
import fcntl
import json
import math
import os
from pathlib import Path
import re
import stat
import time
import uuid

MAX_MESSAGE_BYTES = 1024 * 1024
ERRORS = frozenset(('chrome_permission', 'chrome_verification', 'chrome_no_captions',
                    'chrome_navigation', 'chrome_timeout', 'chrome_failed'))


def _number(value):
    try:
        return type(value) in (int, float) and math.isfinite(value)
    except OverflowError:
        return False


def _directory(path, *, dir_fd=None):
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC, dir_fd=dir_fd)
    try:
        info = os.fstat(fd)
        if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
            raise ValueError('Unsafe job directory.')
        return fd
    except BaseException:
        os.close(fd)
        raise


def _file(fd, name, limit):
    handle = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC, dir_fd=fd)
    try:
        info = os.fstat(handle)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid()
                or info.st_nlink != 1 or stat.S_IMODE(info.st_mode) != 0o600 or info.st_size > limit):
            raise ValueError('Unsafe job file.')
        data = bytearray()
        while len(data) <= limit:
            chunk = os.read(handle, min(8192, limit + 1 - len(data)))
            if not chunk:
                break
            data.extend(chunk)
        if len(data) > limit:
            raise ValueError('Job file too large.')
        return handle, json.loads(data.decode('utf-8'))
    except BaseException:
        os.close(handle)
        raise


def _canonical(source):
    # Only the canonical forms emitted by ReaderMediaRequest cross this boundary.
    return isinstance(source, str) and (re.fullmatch(r'https://www\.youtube\.com/watch\?v=[A-Za-z0-9_-]{11}', source)
        or re.fullmatch(r'https://www\.bilibili\.com/(?:(?:zh-Hant|en)/)?video/BV[A-Za-z0-9]{10}(?:\?p=(?:[2-9]|[1-9][0-9]{1,3}|10000))?', source))


class VideoJobSession:
    """One native connection can claim one private job, retaining its lock until EOF."""
    def __init__(self, root, clock=time.time):
        self.root, self.clock = Path(root), clock
        self.directory = self.request_fd = None
        self.request = None
        self.finished = False
        self.closed = False

    def _live(self):
        try:
            fd, request = _file(self.directory, 'request.json', 4096)
            try:
                if os.fstat(fd).st_ino != os.fstat(self.request_fd).st_ino or request != self.request:
                    return False
            finally:
                os.close(fd)
            # Even an unsafe cancel marker cancels; never follow or read it.
            try:
                os.stat('cancel.json', dir_fd=self.directory, follow_symlinks=False)
                return False
            except FileNotFoundError:
                return self.clock() < self.request['expiresAt']
        except (OSError, ValueError, UnicodeError):
            return False

    def _write(self, name, value):
        try:
            existing = os.stat(name, dir_fd=self.directory, follow_symlinks=False)
        except FileNotFoundError:
            existing = None
        if existing is not None:
            raise ValueError('Job result already exists.')
        data = json.dumps(value, ensure_ascii=False, allow_nan=False).encode('utf-8')
        if len(data) > MAX_MESSAGE_BYTES:
            raise ValueError('Job result too large.')
        temporary = '.write-' + str(uuid.uuid4())
        fd = os.open(temporary, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW, 0o600, dir_fd=self.directory)
        try:
            with os.fdopen(fd, 'wb') as handle:
                handle.write(data); handle.flush(); os.fsync(handle.fileno())
            # Rename keeps the published file single-link at every observable instant.
            # Replacing a raced-in symlink replaces the link itself, never its target.
            os.replace(temporary, name, src_dir_fd=self.directory, dst_dir_fd=self.directory)
        finally:
            try:
                os.unlink(temporary, dir_fd=self.directory)
            except FileNotFoundError:
                pass

    def _claim(self, job):
        if self.request is not None:
            raise ValueError('Already claimed.')
        root = _directory(self.root)
        directory = fd = None
        try:
            directory = _directory(job, dir_fd=root)
            fd, request = _file(directory, 'request.json', 4096)
            now = self.clock()
            if (not isinstance(request, dict) or type(request.get('schemaVersion')) is not int
                or request['schemaVersion'] != 1 or request.get('jobID') != job
                or not _canonical(request.get('sourceURL'))
                or not _number(request.get('createdAt')) or not _number(request.get('expiresAt'))
                or not 0 < request['expiresAt'] - request['createdAt'] <= 180
                or request['createdAt'] > now + 5 or request['expiresAt'] <= now):
                raise ValueError('Invalid request.')
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            self.directory, self.request_fd, self.request = directory, fd, request
            directory = fd = None
            if not self._live():
                raise ValueError('Cancelled job.')
            return {'request': request}
        finally:
            for handle in (root, directory, fd):
                if handle is not None:
                    os.close(handle)

    def _transcript(self, transcript, duration):
        if (not _number(duration) or not 0 < duration <= 7200 or not isinstance(transcript, dict)
            or type(transcript.get('schemaVersion')) is not int or transcript['schemaVersion'] != 1
            or transcript.get('sourceURL') != self.request['sourceURL'] or transcript.get('method') != 'captions'
            or not isinstance(transcript.get('title'), str) or len(transcript['title'].encode('utf-8')) > 4096
            or (transcript.get('language') is not None and (not isinstance(transcript['language'], str)
                or len(transcript['language'].encode('utf-8')) > 64))):
            raise ValueError('Invalid transcript.')
        segments = transcript.get('segments')
        if not isinstance(segments, list) or not 0 < len(segments) <= 20000:
            raise ValueError('Invalid segments.')
        previous, size = -1, 0
        for segment in segments:
            if not isinstance(segment, dict):
                raise ValueError('Invalid segment.')
            start, end, text = (segment.get(k) for k in ('start', 'end', 'text'))
            if (not _number(start) or not _number(end) or not previous <= start < end <= duration
                or start < 0 or not isinstance(text, str) or not text.strip()):
                raise ValueError('Invalid segment.')
            size += len(text.encode('utf-8')); previous = start
            if size > 80000:
                raise ValueError('Transcript too large.')

    def handle(self, value):
        operation = value.get('operation') if isinstance(value, dict) else None
        operation = operation if operation in ('claim', 'status', 'complete', 'fail', 'closed') else None
        try:
            job = value.get('jobID') if isinstance(value, dict) else None
            if (self.closed or not isinstance(value, dict) or value.get('type') != 'video-job' or operation is None
                or not isinstance(job, str) or not re.fullmatch(r'[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}', job)):
                raise ValueError('Invalid message.')
            if operation == 'claim':
                result = self._claim(job)
            else:
                if self.request is None or job != self.request['jobID']:
                    raise ValueError('Unclaimed job.')
                if operation == 'status':
                    result = {'cancelled': not self._live()}
                elif operation == 'closed':
                    self._write('closed.json', {'ok': True}); result = {}
                else:
                    if self.finished or not self._live():
                        raise ValueError('Cancelled or finished job.')
                    if operation == 'complete':
                        self._transcript(value.get('transcript'), value.get('duration'))
                        response = {'ok': True, 'transcript': value['transcript'], 'duration': value['duration']}
                    else:
                        if value.get('error') not in ERRORS:
                            raise ValueError('Unknown error.')
                        response = {'ok': False, 'error': value['error']}
                    # Recheck after validation before publication.
                    if not self._live():
                        raise ValueError('Cancelled job.')
                    self._write('response.json', response); self.finished = True; result = {}
            return {'ok': True, 'operation': operation, **result}
        except (OSError, ValueError, TypeError, UnicodeError):
            return {'ok': False, 'operation': operation, 'error': 'chrome_failed'}

    def close(self):
        if self.closed:
            return
        if self.request is not None and not self.finished and self._live():
            try:
                self._write('response.json', {'ok': False, 'error': 'chrome_failed'})
            except (OSError, ValueError):
                pass
        for fd in (self.request_fd, self.directory):
            if fd is not None:
                os.close(fd)
        self.closed = True
