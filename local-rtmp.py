"""Private stream key and MediaMTX configuration for Patch Streamer's RTMP server."""

import base64
import ipaddress
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import socket
import stat
import subprocess
import sys
import tempfile

PORT = 1935
STATE = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state")
KEY_FILE = STATE / "patch-streamer" / "local-rtmp.key"


def stream_key():
    KEY_FILE.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if not KEY_FILE.exists():
        with tempfile.NamedTemporaryFile(dir=KEY_FILE.parent) as temp:
            temp.write(secrets.token_hex(24).encode("ascii"))
            temp.flush()
            try:
                os.link(temp.name, KEY_FILE)
            except FileExistsError:
                pass
    with os.fdopen(os.open(KEY_FILE, os.O_RDONLY | os.O_NOFOLLOW)) as saved:
        if stat.S_IMODE(os.fstat(saved.fileno()).st_mode) != 0o600:
            raise ValueError("The local stream key file must have mode 0600.")
        key = saved.read(49)
    if not re.fullmatch(r"[a-f0-9]{48}", key):
        raise ValueError("The local stream key file is invalid.")
    return key


def local_address():
    try:
        # UDP connect selects the default interface without sending a packet.
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
            route.connect(("192.0.2.1", PORT))
            return str(ipaddress.IPv4Address(route.getsockname()[0]))
    except OSError:
        return "127.0.0.1"


def serve(key):
    binary = shutil.which("mediamtx")
    if binary is None:
        user_binary = Path.home() / ".local/bin/mediamtx"
        if os.access(user_binary, os.X_OK):
            binary = str(user_binary)
        else:
            raise ValueError("Install MediaMTX to start the local RTMP server.")
    path = f"live/{key}"
    config = {
        "logLevel": "info",
        "rtmpAddress": f"0.0.0.0:{PORT}",
        "rtsp": False,
        "hls": False,
        "webrtc": False,
        "srt": False,
        "moq": False,
        "authInternalUsers": [
            {"user": "any", "ips": ["127.0.0.1"], "permissions": [{"action": "publish", "path": path}]},
            {"user": "any", "permissions": [{"action": "read", "path": path}]},
        ],
        "paths": {path: {"overridePublisher": False}},
    }
    # Keep the generated configuration off disk and replace this process so
    # the shell can terminate the actual server when the toggle is turned off.
    fd = os.memfd_create("patch-streamer-rtmp")
    os.write(fd, json.dumps(config).encode("utf-8"))
    os.set_inheritable(fd, True)
    os.execv(binary, [binary, f"/proc/self/fd/{fd}"])


def preview(key):
    url = f"rtmp://127.0.0.1:{PORT}/live/{key}"
    command = [
        "ffmpeg", "-nostdin", "-loglevel", "error", "-rw_timeout", "3000000",
        "-probesize", "32768", "-analyzeduration", "500000", "-threads", "1",
        "-i", url, "-map", "0:v:0", "-an", "-filter_threads", "1",
        "-vf", "fps=4,scale=480:270:force_original_aspect_ratio=decrease",
        "-threads", "1", "-q:v", "5", "-f", "image2pipe", "-c:v", "mjpeg", "-",
    ]
    with subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as reader:
        # Closing the popup stops this worker and its FFmpeg reader.
        signal.signal(signal.SIGTERM, lambda *_: reader.terminate())
        pending = bytearray()
        try:
            while chunk := reader.stdout.read1(8192):
                pending.extend(chunk)
                while (end := pending.find(b"\xff\xd9")) >= 0:
                    frame = pending[:end + 2]
                    del pending[:end + 2]
                    if frame.startswith(b"\xff\xd8"):
                        print(base64.b64encode(frame).decode("ascii"), flush=True)
                if len(pending) > 256_000:
                    break
        finally:
            if reader.poll() is None:
                reader.kill()


if __name__ == "__main__":
    try:
        mode, = sys.argv[1:]
        key = stream_key()
        if mode == "info":
            print(json.dumps({"url": f"rtmp://{local_address()}:{PORT}/live",
                              "publishUrl": f"rtmp://127.0.0.1:{PORT}/live", "key": key}))
        elif mode == "serve":
            serve(key)
        elif mode == "preview":
            preview(key)
        else:
            raise ValueError("Expected info, serve or preview.")
    except (OSError, ValueError) as error:
        sys.exit(str(error))
