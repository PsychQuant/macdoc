#!/usr/bin/env python3
"""Write minimal tracked changes and comments into a .docx, then verify them.

Usage:
    python3 track_revise.py spec.json input.docx output.docx

Each old/new pair in the spec is diffed character by character, so only the
characters that differ become <w:del>/<w:ins>; inserted text copies the run
properties of the place it goes. Every revision group carries a Word comment.
Whole-paragraph comments change no text (for questions left to the author).

Before writing, the result is checked: rejecting the new revisions must give
back the original, accepting them must give the intended text, and paragraphs
outside the edit must be byte-identical. Any failure writes nothing. The output
path must not exist.

Revisions already in the document are left as they are. A paragraph that holds
some can take a whole-paragraph comment, but no new revision and no anchored
comment. Paragraphs with a text box, and paragraphs inside one, are refused.

Spec (JSON):
    {
      "author": "Reviewer", "initials": "R", "date": "2026-01-01T00:00:00Z",
      "revisions": [
        {"paragraph": "<w14:paraId>"  or  "find": "<text unique to one paragraph>",
         "comment": "<reason, quoting the source>",
         "changes": [{"old": "<text, unique in the paragraph>", "new": "<replacement>"}]}
      ],
      "comments": [{"paragraph": "<paraId>" or "find": "...", "text": "<question>",
                    "anchor": "<optional: text unique in the paragraph; omit to comment the whole paragraph>"}]
    }

Stopgap until che-word-mcp writes tracked replacements itself
(PsychQuant/che-word-mcp#276, #292, #296).
"""
import datetime
import difflib
import json
import os
import re
import sys
import tempfile
import zipfile
import zlib
from html import unescape
from xml.dom import minidom
from xml.parsers.expat import ExpatError
from xml.sax.saxutils import escape

W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
COMMENTS_TYPE = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments"
COMMENTS_CT = "application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"
MAX_UNCOMPRESSED = 512 * 1024 * 1024
PARA_TAG = re.compile(r"<w:p(?: [^>]*)?>|</w:p>")
PPR_TAG = re.compile(r"<w:pPr(?: [^>]*)?>|</w:pPr>")
TRACKED = re.compile(r"<w:(?:ins|del|moveFrom|moveTo)(?: [^>]*)?(?<!/)>")
RUN_REVISION_MARKS = re.compile(
    r"<w:rPrChange [^>]*(?<!/)>.*?</w:rPrChange>|<w:(?:rPrChange|ins|del|moveFrom|moveTo) [^>]*/>", re.S)
RUN = re.compile(r"<w:r(?: [^>]*)?>(?:(?!</w:r>).)*?</w:r>", re.S)
REF_RUN = re.compile(r"<w:r(?: [^>]*)?>(?:<w:rPr>(?:(?!</w:r>).)*?</w:rPr>)?<w:commentReference [^>]*/></w:r>", re.S)
RUN_SHAPE = re.compile(
    r"(<w:r(?: [^>]*)?>)(<w:rPr>.*?</w:rPr>)?((?:<w:lastRenderedPageBreak/>)?)"
    r"<w:t(?: [^>]*)?>([^<]*)</w:t></w:r>", re.S)


class SpecError(Exception):
    pass


class Span:
    """A slice of the document: where it starts and ends, and its text."""

    def __init__(self, xml, start, end):
        self.start, self.end, self.xml = start, end, xml[start:end]


def paragraphs(xml):
    """Every w:p that is not inside another w:p (a text box), in document order.

    Self-closing paragraphs are empty and are left out. The depth is counted, so
    a paragraph that holds a text box ends at its own end tag.
    """
    spans, depth, start = [], 0, 0
    for tag in PARA_TAG.finditer(xml):
        if tag.group(0) == "</w:p>":
            depth -= 1
            if depth == 0:
                spans.append(Span(xml, start, tag.end()))
        elif not tag.group(0).endswith("/>"):
            if depth == 0:
                start = tag.start()
            depth += 1
    return spans


def content_start(p):
    """Offset in paragraph `p` just after its start tag and its w:pPr."""
    begin = p.index(">") + 1
    depth = 0
    for tag in PPR_TAG.finditer(p, begin):
        if depth == 0 and tag.start() != begin:
            return begin  # not the paragraph's own properties
        if tag.group(0).endswith("/>"):
            if depth == 0:
                return tag.end()
        else:
            depth += -1 if tag.group(0) == "</w:pPr>" else 1
            if depth == 0:
                return tag.end()
    return begin


def well_formed(data):
    """Parse-check XML that may come from an untrusted document.

    OOXML parts never carry a DTD, so any DOCTYPE or ENTITY declaration is
    refused before parsing; with no declarations there is nothing to expand.
    """
    text = data.decode("utf-8") if isinstance(data, bytes) else data
    if "<!DOCTYPE" in text or "<!ENTITY" in text:
        raise SpecError("XML with a DOCTYPE or ENTITY declaration is not a valid OOXML part")
    minidom.parseString(text.encode("utf-8"))


# ---------- reading ----------

def plain(fragment):
    return unescape("".join(re.findall(r"<w:t(?: [^>]*)?>([^<]*)</w:t>", fragment)))


def has_text_box(p):
    return len([t for t in PARA_TAG.findall(p) if t != "</w:p>" and not t.endswith("/>")]) > 1


def locate(xml, target):
    """Return the span of the one paragraph a revision or comment targets."""
    spans = paragraphs(xml)
    if "paragraph" in target:
        mark = f'w14:paraId="{target["paragraph"]}"'
        hits = [s for s in spans if mark in s.xml[:s.xml.index(">")]]
        inside = [s for s in spans if s not in hits and mark in s.xml]
        label = f'paragraph {target["paragraph"]}'
    elif "find" in target:
        hits = [s for s in spans if target["find"] in plain(s.xml)]
        inside = []
        label = f'paragraph containing {target["find"]!r}'
    else:
        raise SpecError("each entry needs 'paragraph' (a w14:paraId) or 'find' (unique text)")
    if not hits and inside:
        raise SpecError(f"{label}: it is inside a text box; edit it in Word instead")
    if len(hits) != 1:
        raise SpecError(f"{label}: {'not found, or it is empty' if not hits else f'{len(hits)} matches, need exactly 1'}")
    if has_text_box(hits[0].xml):
        raise SpecError(f"{label}: it holds a text box; edit it in Word instead")
    return hits[0]


def refuse_tracked(p):
    """New revisions are never nested in, or mixed with, somebody's earlier ones."""
    if TRACKED.search(p):
        raise SpecError("the target paragraph already holds tracked changes; accept or reject them first, "
                        "or comment on the whole paragraph (no 'anchor')")


def parse_run(run_xml):
    m = RUN_SHAPE.fullmatch(run_xml)
    if not m:
        raise SpecError("a run in the target paragraph holds more than plain text "
                        f"(tab, break, field or drawing); edit it in Word instead: {run_xml[:120]}")
    return m.group(1), m.group(2) or "", m.group(3), unescape(m.group(4))


# ---------- writing ----------

class Writer:
    def __init__(self, author, date, first_id, first_comment_id):
        self.author, self.date = escape(author, {'"': "&quot;"}), date
        self.first_rev, self.rev, self.cid = first_id, first_id, first_comment_id
        self.insertions = self.deletions = 0
        self.comments = []  # (id, text)

    def next_rev(self):
        self.rev += 1
        return self.rev

    def is_new(self, revision_id):
        return self.first_rev < int(revision_id) <= self.rev

    def new_comment(self, text):
        self.cid += 1
        self.comments.append((self.cid, text))
        return self.cid

    def run(self, ot, rpr, text, deleted=False, pre=""):
        tag = "w:delText" if deleted else "w:t"
        return f'{ot}{rpr}{pre}<{tag} xml:space="preserve">{escape(text)}</{tag}></w:r>'

    def deleted(self, ot, rpr, text, pre=""):
        self.deletions += 1
        return (f'<w:del w:id="{self.next_rev()}" w:author="{self.author}" w:date="{self.date}">'
                f"{self.run(ot, rpr, text, True, pre)}</w:del>")

    def inserted(self, ot, rpr, text):
        self.insertions += 1
        rpr = RUN_REVISION_MARKS.sub("", rpr)  # an earlier reviewer's format revision is not ours to repeat
        return (f'<w:ins w:id="{self.next_rev()}" w:author="{self.author}" w:date="{self.date}">'
                f"{self.run(ot, rpr, text)}</w:ins>")


def range_start(cid):
    return f'<w:commentRangeStart w:id="{cid}"/>'


def range_end(cid):
    return f'<w:commentRangeEnd w:id="{cid}"/><w:r><w:commentReference w:id="{cid}"/></w:r>'


def diff_ops(text, groups, writer):
    """Character-level ops (start, end, inserted, comment id) and each comment's span."""
    ops, spans = [], {}
    for comment, pairs in groups:
        cid = writer.new_comment(comment)
        lo = hi = None
        for pair in pairs:
            old, new = pair["old"], pair["new"]
            count = text.count(old)
            if count != 1:
                raise SpecError(f"{old!r}: {'not found' if not count else f'{count} matches'} in the paragraph")
            base = text.index(old)
            for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, old, new, autojunk=False).get_opcodes():
                if tag != "equal":
                    ops.append((base + i1, base + i2, new[j1:j2], cid))
                    lo = base + i1 if lo is None else min(lo, base + i1)
                    hi = base + i2 if hi is None else max(hi, base + i2)
        if lo is None:
            raise SpecError(f"revision with comment {comment[:40]!r} changes nothing")
        spans[cid] = (lo, hi)
    ops.sort(key=lambda o: (o[0], o[1]))
    for a, b in zip(ops, ops[1:]):
        if a[1] > b[0]:
            raise SpecError("two changes overlap in the same paragraph")
    return ops, spans


def revise_paragraph(p, groups, writer):
    """Return the paragraph with its revisions, and the text it reads once they are accepted."""
    refuse_tracked(p)
    text = plain(p)
    ops, spans = diff_ops(text, groups, writer)
    want, at = [], 0
    for lo, hi, new, _ in ops:
        want += [text[at:lo], new]
        at = hi
    want = "".join(want) + text[at:]
    starts = {}
    for cid, (lo, _) in spans.items():
        starts.setdefault(lo, []).append(cid)
    last_op = {cid: max((o for o in ops if o[3] == cid), key=lambda o: (o[1], o[0])) for cid in spans}
    inserts = {}  # point -> insertions waiting there
    for o in ops:
        if o[0] == o[1]:
            inserts.setdefault(o[0], []).append(o)
    out, last, pos, seen = [], 0, 0, False

    def open_ranges(point):
        for cid in starts.pop(point, []):
            out.append(range_start(cid))

    def insert_at(point, ot, rpr):
        if point not in inserts:
            return
        open_ranges(point)
        for o in inserts.pop(point):
            out.append(writer.inserted(ot, rpr, o[2]))
            if last_op[o[3]] is o:
                out.append(range_end(o[3]))

    for m in text_runs(p):
        out.append(p[last:m.start()])
        last, seen = m.end(), True
        ot, rpr, pre, t = parse_run(m.group(0))
        a, b = pos, pos + len(t)
        pos = b
        if a == b:
            out.append(m.group(0))
            continue
        cuts = sorted({a, b} | {c for o in ops for c in o[:2] if a < c < b})
        for lo, hi in zip(cuts, cuts[1:]):
            insert_at(lo, ot, rpr)  # at a run's start, only the paragraph's first text is still waiting
            open_ranges(lo)
            piece, pr = t[lo - a:hi - a], (pre if lo == a else "")
            op = next((o for o in ops if o[0] <= lo and hi <= o[1] and o[0] < o[1]), None)
            if op is None:
                out.append(writer.run(ot, rpr, piece, pre=pr))
                continue
            out.append(writer.deleted(ot, rpr, piece, pr))
            if hi == op[1]:
                if op[2]:
                    out.append(writer.inserted(ot, rpr, op[2]))
                if last_op[op[3]] is op:
                    out.append(range_end(op[3]))
        insert_at(b, ot, rpr)  # between two runs, new text belongs to the run on its left
    if not seen:
        raise SpecError("target paragraph has no text runs")
    out.append(p[last:])
    return "".join(out), want


def text_runs(p):
    """Runs that carry text. Comment-reference runs hold none and stay as inter-run content."""
    return [m for m in RUN.finditer(p) if not REF_RUN.fullmatch(m.group(0))]


def comment_anchor(p, anchor, text, writer):
    """Wrap the one occurrence of `anchor` in a comment range; the text is unchanged."""
    refuse_tracked(p)
    full = plain(p)
    count = full.count(anchor)
    if not anchor or count != 1:
        raise SpecError(f"anchor {anchor!r}: {'not found' if not count else f'{count} matches'} in the paragraph")
    lo = full.index(anchor)
    hi = lo + len(anchor)
    cid = writer.new_comment(text)
    out, last, pos, opened, closed = [], 0, 0, False, False
    for m in text_runs(p):
        out.append(p[last:m.start()])
        last = m.end()
        ot, rpr, pre, t = parse_run(m.group(0))
        a, b = pos, pos + len(t)
        pos = b
        cuts = sorted({a, b} | {c for c in (lo, hi) if a < c < b})
        if len(cuts) <= 2:  # run not split: keep its bytes
            if a == lo and not opened:
                out.append(range_start(cid))
                opened = True
            out.append(m.group(0))
            if b == hi and opened and not closed and a < b:
                out.append(range_end(cid))
                closed = True
            continue
        for x, y in zip(cuts, cuts[1:]):
            if x == lo and not opened:
                out.append(range_start(cid))
                opened = True
            out.append(writer.run(ot, rpr, t[x - a:y - a], pre=pre if x == a else ""))
            if y == hi and not closed:
                out.append(range_end(cid))
                closed = True
    out.append(p[last:])
    return "".join(out)


def comment_paragraph(p, text, writer):
    """Comment on the whole paragraph. The marks are direct children of the paragraph, never inside a
    link or somebody's revision."""
    if not RUN.search(p):
        raise SpecError("paragraph to comment on has no runs")
    cid = writer.new_comment(text)
    s, e = content_start(p), len(p) - len("</w:p>")
    return p[:s] + range_start(cid) + p[s:e] + range_end(cid) + p[e:]


# ---------- verification ----------

def strip_comment_marks(xml):
    return re.sub(r'<w:commentRange(?:Start|End) w:id="\d+"/>|<w:r><w:commentReference w:id="\d+"/></w:r>', "", xml)


def resolve_new(xml, writer, accept):
    """Accept or reject only the revisions this run wrote."""
    def one(m):
        kind, revision_id, inner = m.groups()
        if not writer.is_new(revision_id):
            return m.group(0)
        if (kind == "ins") != accept:
            return ""
        return inner.replace("w:delText", "w:t")
    return re.sub(r'<w:(ins|del) w:id="(\d+)"[^>]*(?<!/)>(.*?)</w:\1>', one, xml, flags=re.S)


def paragraphs_text(xml):
    return [plain(s.xml) for s in paragraphs(xml)]


def verify(original, revised, expected_by_index, commented, writer):
    bare = strip_comment_marks(revised)
    if paragraphs_text(resolve_new(bare, writer, accept=False)) != paragraphs_text(original):
        raise SpecError("verification failed: rejecting the new revisions does not reproduce the original")
    got = paragraphs_text(resolve_new(bare, writer, accept=True))
    for i, want in expected_by_index.items():
        if got[i] != want:
            raise SpecError(f"verification failed: accept-all paragraph {i} is {got[i]!r}, expected {want!r}")
    before, after = [s.xml for s in paragraphs(original)], [s.xml for s in paragraphs(revised)]
    if len(before) != len(after):
        raise SpecError("verification failed: paragraph count changed")
    touched = set(expected_by_index) | set(commented)
    for i, (b, a) in enumerate(zip(before, after)):
        if i not in touched and a != b:
            raise SpecError(f"verification failed: paragraph {i} changed outside the edit")


# ---------- package ----------

def comments_part(existing, writer, initials):
    items = "".join(
        f'<w:comment w:id="{cid}" w:author="{writer.author}" w:date="{writer.date}" '
        f'w:initials="{escape(initials, {chr(34): "&quot;"})}"><w:p><w:r><w:t xml:space="preserve">'
        f"{escape(text)}</w:t></w:r></w:p></w:comment>" for cid, text in writer.comments)
    if existing is None:
        return (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                f'<w:comments xmlns:w="{W}">{items}</w:comments>')
    opened = re.sub(r"<w:comments((?: [^>]*)?)/>", r"<w:comments\1></w:comments>", existing, count=1)
    head, end, tail = opened.rpartition("</w:comments>")
    if not end:
        raise SpecError("word/comments.xml is not written the way this script can extend; add the comments in Word instead")
    return head + items + end + tail


def register_comments(parts):
    """Make word/comments.xml reachable: a relationship from the document, and a content type.

    A part that exists is not always registered (PsychQuant/che-word-mcp#301), so both are checked.
    """
    rels_name, ct_name = "word/_rels/document.xml.rels", "[Content_Types].xml"
    for name in (rels_name, ct_name):
        if name not in parts:
            raise SpecError(f"{name} is missing from the package")
    rels, ct = parts[rels_name].decode("utf-8"), parts[ct_name].decode("utf-8")
    links = [t for t in re.findall(r"<Relationship [^>]*>", rels) if f'Type="{COMMENTS_TYPE}"' in t]
    targets = [re.search(r'Target="([^"]*)"', t).group(1) for t in links]
    if any(t not in ("comments.xml", "/word/comments.xml") for t in targets):
        raise SpecError(f"the document keeps its comments in {targets[0]}, not in word/comments.xml; "
                        "add the comments in Word instead")
    if not links:
        ids = [int(i) for i in re.findall(r'Id="rId(\d+)"', rels)] or [0]
        rels = add_child(rels, "Relationships", f'<Relationship Id="rId{max(ids) + 1}" Type="{COMMENTS_TYPE}" '
                         'Target="comments.xml"/>')
    if 'PartName="/word/comments.xml"' not in ct:
        ct = add_child(ct, "Types", f'<Override PartName="/word/comments.xml" ContentType="{COMMENTS_CT}"/>')
    parts[rels_name], parts[ct_name] = rels.encode(), ct.encode()


def add_child(xml, root, child):
    opened = re.sub(rf"<{root}((?: [^>]*)?)/>", rf"<{root}\1></{root}>", xml, count=1)
    head, end, tail = opened.rpartition(f"</{root}>")
    if not end:
        raise SpecError(f"no </{root}> to add the comments registration to")
    return head + child + end + tail


def build(spec, parts):
    well_formed(parts["word/document.xml"])
    xml = parts["word/document.xml"].decode("utf-8")
    existing = parts["word/comments.xml"].decode("utf-8") if "word/comments.xml" in parts else None
    used = [int(i) for i in re.findall(r'w:id="(-?\d+)"', xml + (existing or ""))] or [0]
    writer = Writer(spec.get("author", "Reviewer"), spec.get("date") or
                    datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                    max(used) + 1000, max(used))
    original, expected, by_para, commented = xml, {}, {}, []
    for rev in spec.get("revisions", []):
        if not rev.get("comment"):
            raise SpecError("every revision group needs a 'comment' giving its reason and source")
        if not rev.get("changes"):
            raise SpecError("revision group has no 'changes'")
    comments = spec.get("comments", [])
    for c in comments:
        if not c.get("text"):
            raise SpecError("comment entry needs 'text'")
    def index_of(span):
        return [q.start for q in paragraphs(xml)].index(span.start)

    # Anchored comments go on first, against the original text; revisions then skip their markers.
    for c in (c for c in comments if "anchor" in c):
        m = locate(xml, c)
        commented.append(index_of(m))
        xml = xml[:m.start] + comment_anchor(m.xml, c["anchor"], c["text"], writer) + xml[m.end:]
    for rev in spec.get("revisions", []):
        by_para.setdefault(index_of(locate(xml, rev)), []).append((rev["comment"], rev["changes"]))
    spans = paragraphs(xml)
    for i in sorted(by_para, reverse=True):
        m = spans[i]
        revised, expected[i] = revise_paragraph(m.xml, by_para[i], writer)
        xml = xml[:m.start] + revised + xml[m.end:]
    for c in (c for c in comments if "anchor" not in c):
        m = locate(xml, c)
        commented.append(index_of(m))
        xml = xml[:m.start] + comment_paragraph(m.xml, c["text"], writer) + xml[m.end:]
    well_formed(xml)
    verify(original, xml, expected, commented, writer)
    parts["word/document.xml"] = xml.encode("utf-8")
    parts["word/comments.xml"] = comments_part(existing, writer, spec.get("initials", "")).encode("utf-8")
    register_comments(parts)
    for name in ("word/comments.xml", "word/_rels/document.xml.rels", "[Content_Types].xml"):
        well_formed(parts[name])
    return writer


def main(argv):
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 2
    spec_path, src, dst = argv[1:]
    if os.path.exists(dst):
        print(f"refused: {dst} exists; choose a new output path", file=sys.stderr)
        return 2
    try:
        with open(spec_path, encoding="utf-8") as f:
            spec = json.load(f)
        with zipfile.ZipFile(src) as zin:
            infos = zin.infolist()
            size = sum(i.file_size for i in infos)
            if size > MAX_UNCOMPRESSED:
                raise SpecError(f"the package is {size} bytes uncompressed; the limit is {MAX_UNCOMPRESSED}")
            parts = {i.filename: zin.read(i.filename) for i in infos}
        had_comments = "word/comments.xml" in parts
        writer = build(spec, parts)
        write_package(dst, infos, parts, had_comments)
    except (SpecError, ExpatError, KeyError, ValueError, TypeError, AttributeError, OSError, RuntimeError,
            NotImplementedError, zipfile.BadZipFile, zlib.error) as e:
        print(f"refused: {e}", file=sys.stderr)
        return 1
    print(f"ok: {writer.insertions} insertions, {writer.deletions} deletions, "
          f"{len(writer.comments)} comments -> {dst}")
    return 0


def write_package(dst, infos, parts, had_comments):
    """Write next to the output under a name nobody uses, then move it into place."""
    fd, tmp = tempfile.mkstemp(prefix=".track-revise-", suffix=".tmp", dir=os.path.dirname(os.path.abspath(dst)))
    try:
        with os.fdopen(fd, "wb") as f, zipfile.ZipFile(f, "w", zipfile.ZIP_DEFLATED) as zout:
            for info in infos:
                zout.writestr(info, parts[info.filename])
            if not had_comments:
                zout.writestr("word/comments.xml", parts["word/comments.xml"])
        umask = os.umask(0)
        os.umask(umask)
        os.chmod(tmp, 0o666 & ~umask)
        os.replace(tmp, dst)
    except BaseException:
        os.unlink(tmp)
        raise


if __name__ == "__main__":
    sys.exit(main(sys.argv))
