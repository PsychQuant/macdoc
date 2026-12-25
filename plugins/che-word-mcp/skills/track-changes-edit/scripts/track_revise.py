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
outside the edit must be byte-identical. An XML parser, which shares no code
with the writing, checks the text, the comment marks and the nesting once more.
Any failure writes nothing. The output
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
import xml.etree.ElementTree as ElementTree
import zlib
from html import unescape
from xml.dom import minidom
from xml.parsers import expat
from xml.sax.saxutils import escape

W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
COMMENTS_TYPE = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/comments"
COMMENTS_CT = "application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"
MAX_UNCOMPRESSED = 512 * 1024 * 1024
ATTRS = r"""(?:\s(?:"[^"]*"|'[^']*'|[^>"'])*)?"""  # a quoted value may hold ">"
PARA_TAG = re.compile(rf"<w:p{ATTRS}>|</w:p\s*>")
PPR_TAG = re.compile(rf"<w:pPr(?:{ATTRS}|/)>|</w:pPr\s*>")
NOT_MARKUP = re.compile(r"<!--.*?-->|<!\[CDATA\[.*?\]\]>", re.S)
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
    """A paragraph of the document: where it starts and ends, its start tag, and its text."""

    def __init__(self, xml, start, end, tag):
        self.start, self.end, self.xml, self.tag = start, end, xml[start:end], tag


def markup_only(xml):
    """The same text with comments and CDATA blanked out, so what they hold is not taken for tags."""
    return NOT_MARKUP.sub(lambda m: " " * len(m.group(0)), xml)


def paragraphs(xml):
    """Every w:p that is not inside another w:p (a text box), in document order.

    Self-closing paragraphs are empty and are left out. The depth is counted, so
    a paragraph that holds a text box ends at its own end tag.
    """
    spans, depth, start, start_tag = [], 0, 0, ""
    for tag in PARA_TAG.finditer(markup_only(xml)):
        if tag.group(0).startswith("</"):
            depth -= 1
            if depth == 0:
                spans.append(Span(xml, start, tag.end(), start_tag))
        elif not tag.group(0).endswith("/>"):
            if depth == 0:
                start, start_tag = tag.start(), tag.group(0)
            depth += 1
    return spans


def content_start(p):
    """Offset in paragraph `p` just after its start tag and its w:pPr, which must stay the first child."""
    markup = markup_only(p)
    begin = PARA_TAG.match(markup).end()
    first = re.compile(r"\s*").match(markup, begin).end()
    depth = 0
    for tag in PPR_TAG.finditer(markup, begin):
        if depth == 0 and tag.start() != first:
            return begin  # not the paragraph's own properties
        if tag.group(0).endswith("/>"):
            if depth == 0:
                return tag.end()
        else:
            depth += -1 if tag.group(0).startswith("</") else 1
            if depth == 0:
                return tag.end()
    return begin


def well_formed(data, name):
    """Parse-check a part that may come from an untrusted document.

    OOXML parts never carry a DTD, so any DOCTYPE is refused; with no
    declarations there is no entity to expand.
    """
    def refuse(*_):
        raise SpecError(f"{name}: a DOCTYPE or ENTITY declaration does not belong in an OOXML part")
    parser = expat.ParserCreate()
    parser.StartDoctypeDeclHandler = refuse
    try:
        parser.Parse(data, True)
    except (expat.ExpatError, ValueError) as e:
        raise SpecError(f"{name} is not well-formed XML: {e}") from None


# ---------- reading ----------

def plain(fragment):
    return unescape("".join(re.findall(r"<w:t(?: [^>]*)?>([^<]*)</w:t>", fragment)))


def occurrences(text, part):
    """How many places `part` starts at, overlapping ones included: str.count sees one 哈哈 in 哈哈哈."""
    return sum(text.startswith(part, i) for i in range(len(text))) if part else 0


def has_text_box(p):
    return len([t for t in PARA_TAG.findall(markup_only(p)) if t[1] != "/" and not t.endswith("/>")]) > 1


def locate(xml, target):
    """Return the span of the one paragraph a revision or comment targets."""
    spans = paragraphs(xml)
    if "paragraph" in target and "find" in target:
        raise SpecError("give either 'paragraph' or 'find', not both")
    if "paragraph" in target:
        mark = re.compile(rf"""\sw14:paraId\s*=\s*(["']){re.escape(str(target["paragraph"]))}\1""")
        hits = [s for s in spans if mark.search(s.tag)]
        inside = [s for s in spans if s not in hits
                  and any(mark.search(t) for t in PARA_TAG.findall(s.xml) if not t.endswith("/>"))]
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
    def __init__(self, author, date, used):
        self.author, self.date = escape(author, {'"': "&quot;"}), date
        self.used, self.new_revisions = used, set()
        # Word keeps ids in 32 bits: stay clear of very large ones that other tools wrote.
        highest = max((i for i in used if i < 10**9), default=0)
        self.rev, self.cid = max(highest, 0) + 1000, max(highest, 0)
        self.insertions = self.deletions = 0
        self.comments = []  # (id, text)
        self.anchors = {}  # comment id -> the original text it must cover

    def next_rev(self):
        self.rev = self.unused(self.rev)
        self.new_revisions.add(self.rev)
        return self.rev

    def unused(self, number):
        number += 1
        while number in self.used:
            number += 1
        return number

    def is_new(self, revision_id):
        return int(revision_id) in self.new_revisions

    def new_comment(self, text):
        self.cid = self.unused(self.cid)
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
    """Character-level ops (start, end, inserted, comment id, where its `old` starts, its order), each
    comment's span, and the text the paragraph should read once everything is accepted."""
    ops, spans, whole = [], {}, []
    for comment, pairs in groups:
        cid = writer.new_comment(comment)
        lo = hi = None
        for pair in pairs:
            old, new = pair["old"], pair["new"]
            count = occurrences(text, old)
            if count != 1:
                raise SpecError(f"{old!r}: {'not found' if not count else f'{count} matches'} in the paragraph")
            base = text.index(old)
            whole.append((base, base + len(old), new))
            for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, old, new, autojunk=False).get_opcodes():
                if tag != "equal":
                    ops.append((base + i1, base + i2, new[j1:j2], cid, base))
                    lo = base + i1 if lo is None else min(lo, base + i1)
                    hi = base + i2 if hi is None else max(hi, base + i2)
        if lo is None:
            raise SpecError(f"revision with comment {comment[:40]!r} changes nothing")
        spans[cid] = (lo, hi)
    # Two insertions at one point follow the order of the text they belong to, not the order of the spec.
    ops.sort(key=lambda o: (o[0], o[1], o[4]))
    whole.sort()
    for a, b in zip(whole, whole[1:]):
        if a[1] > b[0]:
            raise SpecError("two changes share some of their 'old' text, so the result would depend on the order; "
                            "join them into one change")
    # Worked out from whole old/new pairs, apart from the ops, so that it can catch a mistake in them.
    want, at = [], 0
    for lo, hi, new in whole:
        want += [text[at:lo], new]
        at = hi
    return ops, spans, "".join(want) + text[at:]


def revise_paragraph(p, groups, writer):
    """Return the paragraph with its revisions, and the text it reads once they are accepted."""
    refuse_tracked(p)
    if "<w:fldSimple" in p:
        raise SpecError("the target paragraph holds a field; Word would overwrite a change in its result")
    text = plain(p)
    ops, spans, want = diff_ops(text, groups, writer)
    starts = {}
    for cid, (lo, _) in spans.items():
        starts.setdefault(lo, []).append(cid)
    last_op = {o[3]: o for o in ops}  # ops are in the order they are written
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
    runs = [m for m in RUN.finditer(p) if not REF_RUN.fullmatch(m.group(0))]
    if "".join(plain(m.group(0)) for m in runs) != plain(p):
        raise SpecError("some text of the target paragraph is not in a run this script can read; edit it in Word instead")
    return runs


def comment_anchor(p, anchor, text, writer):
    """Wrap the one occurrence of `anchor` in a comment range; the text is unchanged."""
    refuse_tracked(p)
    full = plain(p)
    count = occurrences(full, anchor)
    if not anchor or count != 1:
        raise SpecError(f"anchor {anchor!r}: {'not found' if not count else f'{count} matches'} in the paragraph")
    lo = full.index(anchor)
    hi = lo + len(anchor)
    cid = writer.new_comment(text)
    writer.anchors[cid] = anchor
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
    if not (opened and closed):
        raise SpecError(f"anchor {anchor!r}: its text could not be marked; comment on the whole paragraph instead")
    out.append(p[last:])
    return "".join(out)


def comment_paragraph(p, text, writer):
    """Comment on the whole paragraph. The marks are direct children of the paragraph, never inside a
    link or somebody's revision."""
    if not RUN.search(p):
        raise SpecError("paragraph to comment on has no runs")
    cid = writer.new_comment(text)
    s, e = content_start(p), p.rindex("</w:p")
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


def parsed(data, name):
    well_formed(data, name)  # also refuses a DOCTYPE, so no entity is ever expanded
    root = ElementTree.fromstring(data)
    if not root.tag.startswith("{" + W + "}"):
        raise SpecError(f"{name} does not use the usual WordprocessingML namespace; edit it in Word instead")
    return root


def ids_in(root):
    """Every w:id in the part, however it is quoted or spaced."""
    values = (e.get(f"{{{W}}}id") for e in root.iter())
    return {int(v) for v in values if v and re.fullmatch(r"-?\d+", v.strip())}


def check_with_parser(original, revised, comments, writer):
    """Check the finished parts with an XML parser: the writing above reads tags with regular expressions, and
    a way of writing a tag that those miss would be missed by a check that uses them too."""
    q = "{" + W + "}"
    tracked = {q + n for n in ("ins", "del", "moveFrom", "moveTo")}

    def new(e):
        value = e.get(q + "id", "")
        return e.tag in (q + "ins", q + "del") and value.isdigit() and writer.is_new(value)

    def text(root, skip, keep_deleted):
        out = []

        def walk(e, inside):
            inside = e if new(e) else inside
            if inside is not None and inside.tag == q + skip:
                return
            if e.tag == q + "t" or (e.tag == q + "delText" and inside is not None and keep_deleted):
                out.append(e.text or "")
            for child in e:
                walk(child, inside)
            if e.tag == q + "p":
                out.append("\n")
        walk(root, None)
        return "".join(out)

    before, after = parsed(original, "word/document.xml"), parsed(revised, "word/document.xml")
    if text(after, "ins", True) != text(before, "ins", False):
        raise SpecError("verification failed: an XML parser reads another text after rejecting the new revisions")
    for e in after.iter():
        if e.tag in tracked:
            inner = [d for d in e.iter() if d is not e and d.tag in tracked]
            if (new(e) and inner) or any(new(d) for d in inner):
                raise SpecError("verification failed: a new revision and an earlier one are nested")
    order = {"commentRangeStart": {}, "commentRangeEnd": {}, "commentReference": {}}
    for place, e in enumerate(after.iter()):
        name = e.tag[len(q):] if e.tag.startswith(q) else ""
        if name in order:
            order[name].setdefault(e.get(q + "id"), []).append(place)
    # What each comment covers, in the original text: new insertions do not count, new deletions do.
    covered, open_ranges = {}, set()

    def cover(e, inserted):
        inserted = inserted or (new(e) and e.tag == q + "ins")
        if e.tag == q + "commentRangeStart":
            open_ranges.add(e.get(q + "id"))
        elif e.tag == q + "commentRangeEnd":
            open_ranges.discard(e.get(q + "id"))
        elif e.tag in (q + "t", q + "delText") and not inserted:
            for cid in open_ranges:
                covered[cid] = covered.get(cid, "") + (e.text or "")
        for child in e:
            cover(child, inserted)
    cover(after, False)
    for cid, anchor in writer.anchors.items():
        if covered.get(str(cid)) != anchor:
            raise SpecError(f"verification failed: comment {cid} covers {covered.get(str(cid))!r}, not {anchor!r}")
    listed = [e.get(q + "id") for e in parsed(comments, "word/comments.xml").iter(q + "comment")]
    for cid, _ in writer.comments:
        marks = [order[name].get(str(cid), []) for name in ("commentRangeStart", "commentRangeEnd", "commentReference")]
        if any(len(m) != 1 for m in marks) or not marks[0] < marks[1] < marks[2] or listed.count(str(cid)) != 1:
            raise SpecError(f"verification failed: comment {cid} is not marked exactly once")


# ---------- package ----------

def comments_part(existing, writer, initials):
    items = "".join(
        f'<w:comment w:id="{cid}" w:author="{writer.author}" w:date="{writer.date}" '
        f'w:initials="{escape(initials, {chr(34): "&quot;"})}"><w:p><w:r><w:t xml:space="preserve">'
        f"{escape(text)}</w:t></w:r></w:p></w:comment>" for cid, text in writer.comments)
    if existing is None:
        return (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
                f'<w:comments xmlns:w="{W}">{items}</w:comments>')
    opened = re.sub(r"<w:comments((?:\s[^>]*)?)/>", r"<w:comments\1></w:comments>", existing, count=1)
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
    # Read with an XML parser: quotes, line breaks and attribute order may be anything.
    links = minidom.parseString(parts[rels_name]).getElementsByTagNameNS("*", "Relationship")
    targets = [e.getAttribute("Target") for e in links if e.getAttribute("Type").endswith("/relationships/comments")]
    if any(t not in ("comments.xml", "./comments.xml", "/word/comments.xml") for t in targets):
        raise SpecError(f"the document keeps its comments in {targets[0]}, not in word/comments.xml; "
                        "add the comments in Word instead")
    if not targets:
        taken, number = {e.getAttribute("Id") for e in links}, 1
        while f"rId{number}" in taken:
            number += 1
        rels = add_child(rels, "Relationships", f'<Relationship Id="rId{number}" Type="{COMMENTS_TYPE}" '
                         'Target="comments.xml"/>')
    overrides = minidom.parseString(parts[ct_name]).getElementsByTagNameNS("*", "Override")
    if "/word/comments.xml" not in [e.getAttribute("PartName").lower() for e in overrides]:
        ct = add_child(ct, "Types", f'<Override PartName="/word/comments.xml" ContentType="{COMMENTS_CT}"/>')
    parts[rels_name], parts[ct_name] = rels.encode(), ct.encode()


def add_child(xml, root, child):
    opened = re.sub(rf"<{root}((?:\s[^>]*)?)/>", rf"<{root}\1></{root}>", xml, count=1)
    head, end, tail = opened.rpartition(f"</{root}>")
    if not end:
        raise SpecError(f"no </{root}> to add the comments registration to")
    return head + child + end + tail


KEYS = {"spec": {"author", "initials", "date", "revisions", "comments"},
        "revision": {"paragraph", "find", "comment", "changes"},
        "change": {"old", "new"},
        "comment": {"paragraph", "find", "anchor", "text"}}


DATE = re.compile(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?(?:Z|[+-]\d\d:\d\d)?")


def utf8_only(data, name):
    """The parts that get new text are written as UTF-8, so they must not say they are anything else."""
    declared = re.match(rb"""\s*<\?xml[^>]*?\sencoding\s*=\s*["']([^"']+)""", data.removeprefix(b"\xef\xbb\xbf"))
    if declared and declared.group(1).lower() not in (b"utf-8", b"utf8"):
        raise SpecError(f"{name} is written in {declared.group(1).decode('ascii', 'replace')}, not UTF-8; "
                        "save the document in Word first")


def check_keys(spec):
    """A misspelled key would otherwise leave part of the spec out and still report ok."""
    entries = [("spec", spec)]
    for rev in spec.get("revisions", []):
        entries.append(("revision", rev))
        entries += [("change", c) for c in rev.get("changes", [])]
    entries += [("comment", c) for c in spec.get("comments", [])]
    for kind, entry in entries:
        unknown = sorted(set(entry) - KEYS[kind])
        if unknown:
            raise SpecError(f"unknown key {unknown[0]!r} in a {kind}; known keys: {', '.join(sorted(KEYS[kind]))}")
    if spec.get("date") and not DATE.fullmatch(str(spec["date"])):
        raise SpecError(f"date {spec['date']!r} is not like 2026-01-01T00:00:00Z")
    if len(entries) == 1:
        raise SpecError("the spec has no 'revisions' and no 'comments'; nothing to write")


def build(spec, parts):
    check_keys(spec)
    for name, data in parts.items():
        # customXml/ holds other programs' data, in any encoding; it is copied as it is.
        if name.endswith((".xml", ".rels")) and not name.startswith("customXml/"):
            well_formed(data, name)
    for name in ("word/document.xml", "word/comments.xml", "word/_rels/document.xml.rels", "[Content_Types].xml"):
        if name in parts:
            utf8_only(parts[name], name)
    xml = parts["word/document.xml"].decode("utf-8")
    existing = parts["word/comments.xml"].decode("utf-8") if "word/comments.xml" in parts else None
    used = ids_in(parsed(parts["word/document.xml"], "word/document.xml"))
    if existing is not None:
        used |= ids_in(parsed(parts["word/comments.xml"], "word/comments.xml"))
    writer = Writer(spec.get("author", "Reviewer"), spec.get("date") or
                    datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), used)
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
    # Every target is looked up in the original document, so 'find' means the text the author wrote.
    index = {s.start: i for i, s in enumerate(paragraphs(xml))}
    at = [index[locate(original, c).start] for c in comments]
    for rev in spec.get("revisions", []):
        by_para.setdefault(index[locate(original, rev).start], []).append((rev["comment"], rev["changes"]))
    commented += at

    def replace(i, edit):
        span = paragraphs(xml)[i]
        return xml[:span.start] + edit(span.xml) + xml[span.end:]

    # Anchored comments go on first, against the original text; revisions then skip their markers.
    for i, c in zip(at, comments):
        if "anchor" in c:
            xml = replace(i, lambda p: comment_anchor(p, c["anchor"], c["text"], writer))
    for i, groups in by_para.items():
        def revise(p):
            revised, expected[i] = revise_paragraph(p, groups, writer)
            return revised
        xml = replace(i, revise)
    for i, c in zip(at, comments):
        if "anchor" not in c:
            xml = replace(i, lambda p: comment_paragraph(p, c["text"], writer))
    well_formed(xml.encode("utf-8"), "word/document.xml")
    verify(original, xml, expected, commented, writer)
    comments_xml = comments_part(existing, writer, spec.get("initials", "")).encode("utf-8")
    check_with_parser(parts["word/document.xml"], xml.encode("utf-8"), comments_xml, writer)
    parts["word/document.xml"], parts["word/comments.xml"] = xml.encode("utf-8"), comments_xml
    register_comments(parts)
    for name in ("word/comments.xml", "word/_rels/document.xml.rels", "[Content_Types].xml"):
        well_formed(parts[name], name)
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
    except (SpecError, expat.ExpatError, KeyError, ValueError, TypeError, AttributeError, OSError, RuntimeError,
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
