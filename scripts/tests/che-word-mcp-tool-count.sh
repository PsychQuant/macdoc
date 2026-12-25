#!/bin/bash
# The tool count of che-word-mcp is written by hand in many files (#301).
# This keeps them equal to each other and, when a binary is given, equal to
# what the server really registers.
#
# Usage:
#   scripts/tests/che-word-mcp-tool-count.sh          # self-test, then check this repo
#   scripts/tests/che-word-mcp-tool-count.sh <root>   # only check the tree at <root>
#
# The binary version written next to a count must be the plugin's
# binary_version, so a pin update fails here until the count is measured again.
#
# CHE_WORD_MCP_BIN=<path to CheWordMCP>: also ask that binary for tools/list.
# Its version must be the plugin's binary_version. Without the variable that
# part is skipped, and the output says so.
#
# The places are an explicit list, and each one must be found: a reworded
# sentence fails here instead of quietly leaving the check. Files are not
# searched for other numbers, because release histories hold old counts on
# purpose. A new place that states the count has to be added to the list.

set -u
SELF=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")
REPO=$(cd "$(dirname "$SELF")/../.." && pwd)

check_tree() {   # root
    python3 -I - "$1" "${CHE_WORD_MCP_BIN:-}" <<'PY'
import json, re, subprocess, sys, threading
from pathlib import Path

root, binary = Path(sys.argv[1]), sys.argv[2]
PLUGIN = "plugins/che-word-mcp/"
SKILL = PLUGIN + "skills/che-word-mcp/SKILL.md"
TOTAL = [
    (".claude-plugin/marketplace.json", r"Swift-native OOXML 讀寫，(\d+) tools"),
    (PLUGIN + ".claude-plugin/plugin.json", r"Swift-native OOXML 讀寫，(\d+) tools"),
    (PLUGIN + ".mcp.json", r"Swift-native OOXML 讀寫，(\d+) tools"),
    (PLUGIN + "CLAUDE.md", r"(\d+) tools（binary "),
    (PLUGIN + "CLAUDE.md", r"^### MCP Tools \((\d+)\)"),
    (PLUGIN + "README.md", r"\*\*(\d+) 個工具\*\*（binary "),
    (PLUGIN + "README.md", r"^- \*\*工具數\*\*：(\d+)"),
    (SKILL, r"Swift-native OOXML server, (\d+) tools"),
    (SKILL, r"\*\*(\d+) tools\*\* \(binary "),
    (SKILL, r"^## Tool Categories \((\d+) total\)"),
    ("README.md", r"Word \(\.docx\) MCP server（OOXML 讀寫，(\d+) 工具）"),
    ("CLAUDE.md", r"Word 文件處理 MCP（(\d+) 工具"),
    ("CLAUDE.md", r"^#### che-word-mcp（(\d+) 工具"),
    ("CLAUDE.md", r"`Sources/CheWordMCP/Server\.swift` - MCP 伺服器主體（(\d+) 工具"),
    ("docs/modular-architecture.md", r"直接讀寫 Word, (\d+) tools"),
    ("docs/modular-architecture.md", r"做 Word 操作（(\d+) tools"),
    ("docs/modular-architecture.md", r"← (\d+) 個 tools 直接操作"),
]
SESSION = [
    (SKILL, r"(\d+) tools \(all except the \d+ that take no `doc_id`\)"),
    (PLUGIN + "CLAUDE.md", r"^\| Session \| `doc_id` \| (\d+) \|"),
]
NO_DOC_ID = [
    (SKILL, r"\d+ tools \(all except the (\d+) that take no `doc_id`\)"),
    (SKILL, r"^The (\d+) tools without `doc_id`"),
    (PLUGIN + "CLAUDE.md", r"不帶 `doc_id` 的 (\d+) 個"),
    (PLUGIN + "README.md", r"不帶 `doc_id` 的工具有 (\d+) 個"),
]
# The binary each count was measured with, next to the count, and the pinned
# one. After a pin update they differ until someone measures again.
BINARY = [
    (PLUGIN + ".claude-plugin/plugin.json", r'^\s*"binary_version": "([\d.]+)"'),
    (PLUGIN + "CLAUDE.md", r"\d+ tools（binary ([\d.]+)"),
    (PLUGIN + "README.md", r"\*\*\d+ 個工具\*\*（binary ([\d.]+)"),
    (PLUGIN + "README.md", r"^- \*\*工具數\*\*：\d+（binary ([\d.]+)"),
    (SKILL, r"\*\*\d+ tools\*\* \(binary ([\d.]+)"),
    ("CLAUDE.md", r"Word 文件處理 MCP（\d+ 工具，binary ([\d.]+)"),
    ("CLAUDE.md", r"^#### che-word-mcp（\d+ 工具，binary ([\d.]+)"),
    ("CLAUDE.md", r"`Sources/CheWordMCP/Server\.swift` - MCP 伺服器主體（\d+ 工具，binary ([\d.]+)"),
    ("docs/modular-architecture.md", r"直接讀寫 Word, \d+ tools，binary ([\d.]+)"),
    ("docs/modular-architecture.md", r"做 Word 操作（\d+ tools，binary ([\d.]+)"),
]
errors = []


def collect(label, places):
    """The one value all places agree on, or None after recording why not."""
    found = []
    for name, pattern in places:
        path = root / name
        text = path.read_text(encoding="utf-8") if path.is_file() else ""
        matches = list(re.finditer(pattern, text, re.M))
        if not matches:
            errors.append(f"{name}：找不到{label}（樣式 {pattern}）")
        for m in matches:
            found.append((m[1], name, text.count("\n", 0, m.start(1)) + 1))
    if len({n for n, _, _ in found}) > 1:
        errors.append(f"{label}不一致：")
        errors.extend(f"  {name}:{line}: {n}" for n, name, line in found)
        return None
    return found[0][0] if found else None


def ask(path):
    """(version, tools) reported by the server at path."""
    messages = [
        {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
            "protocolVersion": "2024-11-05", "capabilities": {},
            "clientInfo": {"name": "tool-count-check", "version": "1"}}},
        {"jsonrpc": "2.0", "method": "notifications/initialized"},
        {"jsonrpc": "2.0", "id": 2, "method": "tools/list"},
    ]
    server = subprocess.Popen([path], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, bufsize=0)
    timer = threading.Timer(60, server.kill)
    timer.start()
    try:
        server.stdin.write("".join(json.dumps(m) + "\n" for m in messages).encode())
        results = {}
        for line in server.stdout:
            reply = json.loads(line)
            if "result" in reply:
                results[reply.get("id")] = reply["result"]
            if 2 in results:
                break
        return results[1]["serverInfo"]["version"], results[2]["tools"]
    finally:
        timer.cancel()
        server.kill()
        server.wait()


def count(label, places):
    value = collect(label, places)
    return None if value is None else int(value)


def differs(message, places):
    """Records message and every place that states the number."""
    errors.append(message + "：")
    for name, pattern in places:
        text = (root / name).read_text(encoding="utf-8")
        errors.extend(f"  {name}:{text.count(chr(10), 0, m.start(1)) + 1}: {m[1]}" for m in re.finditer(pattern, text, re.M))


total = count("工具總數", TOTAL)
session = count("要 doc_id 的工具數", SESSION)
no_doc_id = count("不帶 doc_id 的工具數", NO_DOC_ID)
if collect("量工具數時的 binary 版本", BINARY) is None:
    errors.append("  binary_version 更新後，要用新的 binary 重新量工具數（設 CHE_WORD_MCP_BIN），再改文件的數字與版本")
if None not in (total, session, no_doc_id) and session + no_doc_id != total:
    errors.append(f"要 doc_id 的 {session} 個加不帶 doc_id 的 {no_doc_id} 個，不等於總數 {total}")

if not binary:
    print("略過：沒有設 CHE_WORD_MCP_BIN，文件的數字沒有和 server 實際註冊的工具數比對")
else:
    manifest = root / PLUGIN / ".claude-plugin/plugin.json"
    pinned = json.loads(manifest.read_text(encoding="utf-8"))["binary_version"]
    try:
        version, tools = ask(binary)
    except (OSError, ValueError, KeyError) as error:
        errors.append(f"CHE_WORD_MCP_BIN 沒有回應 tools/list：{error!r}")
    else:
        with_doc_id = sum("doc_id" in t.get("inputSchema", {}).get("properties", {}) for t in tools)
        if version != pinned:
            errors.append(f"版本不符：CHE_WORD_MCP_BIN 是 {version}，plugin.json 的 binary_version 是 {pinned}")
        else:
            print(f"server {version} 註冊 {len(tools)} 個工具，其中 {with_doc_id} 個收 doc_id")
            if total is not None and len(tools) != total:
                differs(f"server 註冊 {len(tools)} 個工具，文件寫 {total}", TOTAL)
            if session is not None and with_doc_id != session:
                differs(f"server 有 {with_doc_id} 個工具收 doc_id，文件寫 {session}", SESSION)

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print(f"che-word-mcp 工具數一致：{total}（要 doc_id 的 {session}，不帶的 {no_doc_id}）")
PY
}

if [ $# -gt 0 ]; then
    check_tree "$1"
    exit $?
fi

# ---- self-test on copies ----

WORK=$(mktemp -d) || exit 1
trap 'rm -rf "$WORK"' EXIT
FAILS=0
PLUGIN=plugins/che-word-mcp
SKILL=$PLUGIN/skills/che-word-mcp/SKILL.md
TOTAL=$(sed -nE 's/^## Tool Categories \(([0-9]+) total\)$/\1/p' "$REPO/$SKILL")
SESSION=$(sed -nE 's/^\| Session \| `doc_id` \| ([0-9]+) \|.*/\1/p' "$REPO/$PLUGIN/CLAUDE.md")
PINNED=$(sed -nE 's/^ *"binary_version": "([^"]+)".*/\1/p' "$REPO/$PLUGIN/.claude-plugin/plugin.json")

copy() {
    local file
    rm -rf "$WORK/tree"
    for file in .claude-plugin/marketplace.json README.md CLAUDE.md docs/modular-architecture.md \
        $PLUGIN/.claude-plugin/plugin.json $PLUGIN/.mcp.json $PLUGIN/CLAUDE.md $PLUGIN/README.md "$SKILL"; do
        mkdir -p "$(dirname "$WORK/tree/$file")"
        cp "$REPO/$file" "$WORK/tree/$file"
    done
}

replace() {   # file below the copy, sed -E script; it must change the file
    sed -E "$2" "$WORK/tree/$1" > "$WORK/edited"
    if cmp -s "$WORK/edited" "$WORK/tree/$1"; then
        echo "  FAIL setup: '$2' changed nothing in $1" >&2
        FAILS=$((FAILS + 1))
    fi
    cp "$WORK/edited" "$WORK/tree/$1"
}

server() {   # version, tools with doc_id, tools without
    python3 -I - "$WORK/server" "$@" <<'PY'
import json, os, sys
path, version, session, rest = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
tools = [{"name": f"s{i}", "inputSchema": {"properties": {"doc_id": {}}}} for i in range(session)]
tools += [{"name": f"r{i}", "inputSchema": {"properties": {}}} for i in range(rest)]
replies = [{"jsonrpc": "2.0", "id": 1, "result": {"serverInfo": {"name": "fake", "version": version}}},
           {"jsonrpc": "2.0", "id": 2, "result": {"tools": tools}}]
with open(path, "w", encoding="utf-8") as f:
    # Reads the three messages first, as the real server does.
    f.write("#!/bin/bash\nread -r _; read -r _; read -r _\ncat <<'REPLIES'\n")
    f.write("".join(json.dumps(r) + "\n" for r in replies) + "REPLIES\n")
os.chmod(path, 0o755)
PY
}

expect() {   # name, exit status, text the output must hold, [binary]
    CHE_WORD_MCP_BIN="${4:-}" /bin/bash "$SELF" "$WORK/tree" > "$WORK/out" 2>&1
    local status=$?
    if [ "$status" -eq "$2" ] && grep -qF -- "$3" "$WORK/out"; then
        echo "  ok   $1"
    else
        echo "  FAIL $1 (exit $status, wanted $2 and \"$3\")" >&2
        sed 's/^/       /' "$WORK/out" >&2
        FAILS=$((FAILS + 1))
    fi
}

copy
expect "no binary: passes and says what was skipped" 0 "略過：沒有設 CHE_WORD_MCP_BIN"

replace "$SKILL" "s/^## Tool Categories \($TOTAL/## Tool Categories (1/"
line=$(grep -n '^## Tool Categories' "$REPO/$SKILL" | cut -d: -f1)
expect "one different count fails and names the place" 1 "$SKILL:$line: 1"

copy
replace $PLUGIN/README.md "s/$TOTAL 個工具/許多工具/"
expect "a place that lost its number fails" 1 "$PLUGIN/README.md：找不到工具總數"

copy
echo "- v0.0.1：245 個工具" >> "$WORK/tree/$PLUGIN/README.md"
expect "an old count in the history is not read" 0 "工具數一致：$TOTAL"

copy
replace $PLUGIN/CLAUDE.md "s/^(\| Session \| \`doc_id\` \| )$SESSION/\11/"
expect "different session counts fail" 1 "要 doc_id 的工具數不一致"

replace "$SKILL" "s/$SESSION tools \(all/1 tools (all/"
expect "session and other tools must add up to the total" 1 "不等於總數 $TOTAL"

copy
replace $PLUGIN/.claude-plugin/plugin.json 's/^( *"binary_version": ")[^"]+/\199.0.0/'
line=$(grep -n '"binary_version"' "$REPO/$PLUGIN/.claude-plugin/plugin.json" | cut -d: -f1)
expect "a new pin fails until the count is measured again" 1 "$PLUGIN/.claude-plugin/plugin.json:$line: 99.0.0"

copy
replace CLAUDE.md "s/^(#### che-word-mcp（$TOTAL 工具，binary )[0-9.]+/\10.0.1/"
expect "one place that names another binary fails" 1 "CLAUDE.md:$(grep -n '^#### che-word-mcp（' "$REPO/CLAUDE.md" | cut -d: -f1): 0.0.1"

copy
server "$PINNED" "$SESSION" $((TOTAL - SESSION))
expect "a server with the documented count passes" 0 "註冊 $TOTAL 個工具" "$WORK/server"
server "$PINNED" "$SESSION" $((TOTAL - SESSION + 1))
expect "a server with one more tool fails" 1 "註冊 $((TOTAL + 1)) 個工具，文件寫 $TOTAL" "$WORK/server"
server "$PINNED" $((SESSION - 1)) $((TOTAL - SESSION + 1))
line=$(grep -n '^## Tool Categories' "$REPO/$SKILL" | cut -d: -f1)
server "$PINNED" "$SESSION" $((TOTAL - SESSION + 1))
expect "a different server count names every place" 1 "$SKILL:$line: $TOTAL" "$WORK/server"
server "$PINNED" $((SESSION - 1)) $((TOTAL - SESSION + 1))
expect "a server with fewer doc_id tools fails" 1 "$((SESSION - 1)) 個工具收 doc_id，文件寫 $SESSION" "$WORK/server"
server 0.0.1 "$SESSION" $((TOTAL - SESSION))
expect "a server of another version fails" 1 "版本不符" "$WORK/server"
expect "a program that does not answer fails" 1 "沒有回應 tools/list" /usr/bin/true

# ---- this repo, with the real binary when one is given ----

echo "  this repo:"
check_tree "$REPO" || FAILS=$((FAILS + 1))

if [ "$FAILS" -ne 0 ]; then
    echo "che-word-mcp-tool-count: $FAILS failure(s)" >&2
    exit 1
fi
echo "che-word-mcp-tool-count: all passed"
