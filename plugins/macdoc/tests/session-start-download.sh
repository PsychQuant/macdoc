#!/bin/bash
# The download of the SessionStart hook, end to end against a local stand-in for
# github.com (#387): it does not block the session, only one session downloads at
# a time, an interrupted download goes on where it stopped, and what does not
# match the pin is not installed.
#
# The stand-in is a proxy that answers for github.com with its own certificate.
# Needs a Developer ID signed macdoc as the thing to download; any release will do.

set -euo pipefail

PLUGIN=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
SIGNED_FIXTURE="${MACDOC_SIGNED_FIXTURE:-$HOME/bin/macdoc}"
REQUIREMENT='=anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate leaf[subject.OU] = "6W377FS7BS"'

fail() { echo "FAIL: $1" >&2; exit 1; }

/usr/bin/python3 - "$PLUGIN/hooks/hooks.json" <<'PY' || fail "hooks.json does not run the hook in the background"
import json, sys
hooks = [h for g in json.load(open(sys.argv[1]))["hooks"]["SessionStart"] for h in g["hooks"]]
sys.exit(0 if hooks and all(h.get("async") is True for h in hooks) else 1)
PY

if [ "$(/usr/bin/uname -m)" != arm64 ] \
    || ! /usr/bin/codesign --verify --strict -R "$REQUIREMENT" "$SIGNED_FIXTURE" 2>/dev/null; then
    echo "SKIP: download cases (need arm64 and a signed macdoc; set MACDOC_SIGNED_FIXTURE)"
    exit 0
fi

T=$(mktemp -d "${TMPDIR:-/tmp}/macdoc-session-start-download.XXXXXX")
SERVER=
trap '[ -z "$SERVER" ] || kill "$SERVER" 2>/dev/null || true; rm -rf "$T"' EXIT

cp "$SIGNED_FIXTURE" "$T/asset"   # ~/bin may change while this runs
cp "$SIGNED_FIXTURE" "$T/newer"; chmod 755 "$T/newer"   # a release fetched with gh is not executable
SHA=$(/usr/bin/shasum -a 256 "$T/asset" | /usr/bin/awk '{print $1}')
SIZE=$(/usr/bin/stat -f %z "$T/asset")
PART=$((SIZE / 3))   # how much of it a broken download has
echo "$SHA  macdoc" > "$T/asset.sha256"

# A copy of the plugin whose pin is the fixture.
mkdir -p "$T/plugin/.claude-plugin"
cp -R "$PLUGIN/hooks" "$T/plugin/hooks"
printf '{\n  "binary_version": "2.0.0",\n  "binary_sha256": "%s"\n}\n' "$SHA" > "$T/plugin/.claude-plugin/plugin.json"

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=github.com \
    -config <(printf '[req]\ndistinguished_name=d\nx509_extensions=e\n[d]\n[e]\nsubjectAltName=DNS:github.com\nbasicConstraints=critical,CA:TRUE\n') \
    -keyout "$T/key.pem" -out "$T/cert.pem" 2>/dev/null

cat > "$T/server.py" <<'PY'
import os, re, socketserver, ssl, sys, time
T = sys.argv[1]
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain(T + "/cert.pem", T + "/key.pem")

def option(name):
    try: return open(T + "/" + name).read().strip()
    except OSError: return ""

class Proxy(socketserver.BaseRequestHandler):
    def head(self, s):
        data = b""
        while b"\r\n\r\n" not in data:
            chunk = s.recv(4096)
            if not chunk: return ""
            data += chunk
        return data.decode()
    def handle(self):
        if not self.head(self.request).startswith("CONNECT github.com:443 "): return
        self.request.sendall(b"HTTP/1.1 200 OK\r\n\r\n")
        try:
            s = ctx.wrap_socket(self.request, server_side=True)
            head = self.head(s)
        except OSError: return
        if not head: return
        path = head.split()[1]
        if option("refuse"):
            s.sendall(b"HTTP/1.1 503 Service Unavailable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); s.close(); return
        with open(T + "/asset" + (".sha256" if path.endswith(".sha256") else ""), "rb") as f: body = f.read()
        start = 0
        if not path.endswith(".sha256"):
            m = re.search(r"(?im)^range: *bytes=(\d+)-", head)
            start = int(m.group(1)) if m and not option("no_range") else 0
            with open(T + "/requests", "a") as log: log.write("%d\n" % start)
            if start >= len(body):
                s.sendall(b"HTTP/1.1 416 Range Not Satisfiable\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"); s.close(); return
        s.sendall(("HTTP/1.1 %s\r\nContent-Length: %d\r\n%sConnection: close\r\n\r\n" % (
            "206 Partial Content" if start else "200 OK", len(body) - start,
            "Content-Range: bytes %d-%d/%d\r\n" % (start, len(body) - 1, len(body)) if start else "")).encode())
        stop = option("stop_at")
        end = int(stop) if stop and not path.endswith(".sha256") else len(body)
        try:
            half = start + (end - start) // 2
            s.sendall(body[start:half])
            open(T + "/half", "w").close()
            time.sleep(float(option("pause") or 0))
            while os.path.exists(T + "/hold"): time.sleep(0.05)
            s.sendall(body[half:end])
            s.close()
        except OSError: pass

class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True
srv = Server(("127.0.0.1", 0), Proxy)
with open(T + "/port.tmp", "w") as f: f.write(str(srv.server_address[1]))
os.rename(T + "/port.tmp", T + "/port")
srv.serve_forever()
PY
/usr/bin/python3 "$T/server.py" "$T" 2>"$T/server.err" &
SERVER=$!
disown "$SERVER"
wait_for() { local _; for _ in $(seq 1 200); do [ -e "$1" ] && return; sleep 0.05; done; fail "waited in vain for $1: $(cat "$T/server.err")"; }
wait_for "$T/port"
PORT=$(cat "$T/port")

BIN="$T/bin"
fresh() { rm -rf "$BIN"; mkdir "$BIN"; rm -f "$T/requests" "$T/half" "$T/stop_at" "$T/pause" "$T/no_range" "$T/refuse" "$T/hold"; : > "$T/requests"; }
run_hook() {   # <stderr file>
    MACDOC_INSTALL_DIR="$BIN" https_proxy="http://127.0.0.1:$PORT" CURL_CA_BUNDLE="$T/cert.pem" NO_PROXY="" no_proxy="" \
        /bin/bash "$T/plugin/hooks/session-start.sh" 2>"$1"
}
requests() { /usr/bin/tr '\n' ' ' < "$T/requests"; }
partials() { find "$BIN" -name '.macdoc.partial.*' -o -name '.macdoc.download.*'; }
installed() {
    cmp -s "$T/asset" "$BIN/macdoc" && [ "$(cat "$BIN/.macdoc.installed_version")" = 2.0.0 ] && [ -x "$BIN/macdoc" ]
}

# Three sessions at once: one download, and all of them end with the release in place.
fresh; echo 1 > "$T/pause"
run_hook "$T/e1" & p1=$!; run_hook "$T/e2" & p2=$!; run_hook "$T/e3" & p3=$!
wait "$p1"; wait "$p2"; wait "$p3"
[ "$(requests)" = "0 " ] || fail "three sessions sent these downloads: $(requests)"
installed || fail "the release was not installed: $(cat "$T"/e?)"
[ -z "$(partials)" ] || fail "left over after an install: $(partials)"

# The connection breaks: the hook ends softly, installs nothing and keeps what it has.
fresh; echo "$PART" > "$T/stop_at"
run_hook "$T/e1" || fail "a broken download made the hook fail"
[ ! -e "$BIN/macdoc" ] || fail "a broken download was installed"
part=$(partials)
[ -n "$part" ] && [ "$(/usr/bin/stat -f %z "$part")" = "$PART" ] || fail "the broken download was not kept: ${part:-nothing}"
# The next session asks for the rest only.
rm "$T/stop_at"; : > "$T/requests"
run_hook "$T/e1"
[ "$(requests)" = "$PART " ] || fail "the next session did not go on where the last one stopped: $(requests)"
installed || fail "a resumed download was not installed: $(cat "$T/e1")"

# A server that is out of order for a while costs none of what is there.
fresh; /usr/bin/head -c "$PART" "$T/asset" > "$BIN/.macdoc.partial.$SHA"; echo yes > "$T/refuse"
run_hook "$T/e1"
[ "$(/usr/bin/stat -f %z "$BIN/.macdoc.partial.$SHA")" = "$PART" ] || fail "an error of the server lost the part"
# One that cannot continue a download gets a new start the next time.
rm "$T/refuse"; echo yes > "$T/no_range"
run_hook "$T/e1"; run_hook "$T/e1"
installed || fail "no recovery where a download cannot be continued: $(cat "$T/e1")"

# A hook that is ended in the middle leaves its part, and nobody is locked out.
fresh; echo 30 > "$T/pause"
MACDOC_INSTALL_DIR="$BIN" https_proxy="http://127.0.0.1:$PORT" CURL_CA_BUNDLE="$T/cert.pem" NO_PROXY="" no_proxy="" \
    /bin/bash -c 'set -m; /bin/bash "$1" 2>/dev/null & echo $! > "$2"; wait 2>/dev/null' _ "$T/plugin/hooks/session-start.sh" "$T/group" & killer=$!
wait_for "$T/half"; sleep 0.5
kill -9 -- "-$(cat "$T/group")"; { wait "$killer" || true; } 2>/dev/null
echo 0 > "$T/pause"; : > "$T/requests"
run_hook "$T/e1"
[ "$(requests)" != "0 " ] && installed || fail "after a killed hook: requests $(requests), $(cat "$T/e1")"

# Bytes that do not match the pin are thrown away, so that they cannot block every later session.
for bytes in "$SIZE" 1000; do
    fresh; /usr/bin/head -c "$bytes" /dev/zero > "$BIN/.macdoc.partial.$SHA"
    run_hook "$T/e1"
    [ ! -e "$BIN/macdoc" ] || fail "bytes that do not match the pin were installed"
    [ -z "$(partials)" ] || fail "bytes that do not match the pin were kept ($bytes)"
    run_hook "$T/e1"
    installed || fail "no recovery from a bad partial download of $bytes bytes: $(cat "$T/e1")"
done

# A link in the place of the part is not followed, and the part of another
# release stays until it is old.
fresh; echo untouched > "$T/victim"; ln -s "$T/victim" "$BIN/.macdoc.partial.$SHA"
echo new > "$BIN/.macdoc.partial.newer"; echo old > "$BIN/.macdoc.partial.older"; touch -t 202001010000 "$BIN/.macdoc.partial.older"
run_hook "$T/e1"
[ "$(cat "$T/victim")" = untouched ] || fail "the download was written through a link"
installed && [ ! -L "$BIN/macdoc" ] || fail "not installed where the part was a link: $(cat "$T/e1")"
[ "$(partials)" = "$BIN/.macdoc.partial.newer" ] || fail "parts of other releases after an install: $(partials)"

# A newer release that arrives during the download stays (#385). The server holds
# the rest back until that release is in place, however long the copy takes.
fresh; touch "$T/hold"
run_hook "$T/e1" & p1=$!
wait_for "$T/half"
cp "$T/newer" "$BIN/macdoc"; echo 9.0.0 > "$BIN/.macdoc.installed_version"
rm "$T/hold"
wait "$p1"
[ "$(cat "$BIN/.macdoc.installed_version")" = 9.0.0 ] && grep -q 'keeping macdoc v9.0.0' "$T/e1" \
    || fail "a newer release was replaced after the download: $(cat "$T/e1")"

echo "PASS: SessionStart downloads in the background, once, and resumes"
