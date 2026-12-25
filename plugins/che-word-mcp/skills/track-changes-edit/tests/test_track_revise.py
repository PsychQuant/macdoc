"""Tests for track_revise.py, using synthetic documents built in the test.

Run with:
    python3 -m unittest discover -s plugins/che-word-mcp/skills/track-changes-edit/tests
"""
import json
import pathlib
import re
import subprocess
import tempfile
import unittest
import zipfile
from html import unescape

SCRIPT = pathlib.Path(__file__).resolve().parents[1] / "scripts" / "track_revise.py"
W = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
W14 = "http://schemas.microsoft.com/office/word/2010/wordml"

CONTENT_TYPES = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/word/document.xml" '
    'ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
    "{extra}</Types>"
)
ROOT_RELS = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" '
    'Target="word/document.xml"/></Relationships>'
)
DOC_RELS = (
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" '
    'Target="styles.xml"/>{extra}</Relationships>'
)

BLUE = '<w:rPr><w:color w:val="0000FF"/></w:rPr>'
BOLD = "<w:rPr><w:b/></w:rPr>"

PARAS = [
    # (paraId, inner XML)
    ("00000001", f'<w:r>{BLUE}<w:t>小組選定甲案，並於下次會面說明甲案進度。</w:t></w:r>'),
    ("00000002", f'<w:r>{BLUE}<w:t xml:space="preserve">費用由 </w:t></w:r>'
                 f'<w:proofErr w:type="spellStart"/>'
                 f'<w:r>{BOLD}<w:lastRenderedPageBreak/><w:t>甲方</w:t></w:r>'
                 f'<w:proofErr w:type="spellEnd"/>'
                 f'<w:r>{BLUE}<w:t>負擔。</w:t></w:r>'),
    ("00000003", '<w:r><w:t>R&amp;D 團隊另行處理。</w:t></w:r>'),
    ("00000004", '<w:r><w:t>這段不需要修改。</w:t></w:r>'),
]


def document_xml(paras=PARAS):
    body = "".join(f'<w:p w14:paraId="{pid}">{inner}</w:p>' for pid, inner in paras)
    return (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
            f'<w:document xmlns:w="{W}" xmlns:w14="{W14}"><w:body>{body}</w:body></w:document>')


def build_docx(path, with_comments=False):
    extra_ct = extra_rels = ""
    files = {"word/document.xml": document_xml(), "word/styles.xml":
             f'<?xml version="1.0" encoding="UTF-8"?><w:styles xmlns:w="{W}"/>'}
    if with_comments:
        extra_ct = ('<Override PartName="/word/comments.xml" ContentType='
                    '"application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"/>')
        extra_rels = ('<Relationship Id="rId9" Type="http://schemas.openxmlformats.org/officeDocument/2006/'
                      'relationships/comments" Target="comments.xml"/>')
        files["word/comments.xml"] = (
            f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?><w:comments xmlns:w="{W}">'
            '<w:comment w:id="0" w:author="Earlier" w:initials="E"><w:p><w:r><w:t>既有註解</w:t></w:r></w:p>'
            "</w:comment></w:comments>")
    files["[Content_Types].xml"] = CONTENT_TYPES.format(extra=extra_ct)
    files["_rels/.rels"] = ROOT_RELS
    files["word/_rels/document.xml.rels"] = DOC_RELS.format(extra=extra_rels)
    with zipfile.ZipFile(path, "w") as z:
        for name, data in files.items():
            z.writestr(name, data)


def run(spec, src, dst):
    spec_path = pathlib.Path(dst).with_suffix(".json")
    spec_path.write_text(json.dumps(spec, ensure_ascii=False), encoding="utf-8")
    proc = subprocess.run(["python3", str(SCRIPT), str(spec_path), str(src), str(dst)],
                          capture_output=True, text=True, timeout=30)
    return proc


def part(path, name):
    with zipfile.ZipFile(path) as z:
        return z.read(name).decode("utf-8")


def para(xml, pid):
    m = re.search(rf'<w:p [^>]*w14:paraId="{pid}"[^>]*>.*?</w:p>', xml, re.S)
    assert m, pid
    return m.group(0)


def text_of(fragment, tag="w:t"):
    return unescape("".join(re.findall(rf"<{tag}(?: [^>]*)?>([^<]*)</{tag}>", fragment)))


def accept_all(p):
    p = re.sub(r"<w:del [^>]*>.*?</w:del>", "", p, flags=re.S)
    return text_of(p)


def reject_all(p):
    p = re.sub(r"<w:ins [^>]*>.*?</w:ins>", "", p, flags=re.S)
    return text_of(p.replace("w:delText", "w:t"))


def tracked(p, kind):
    tag = "w:delText" if kind == "del" else "w:t"
    return [text_of(m.group(1), tag) for m in re.finditer(rf"<w:{kind} [^>]*>(.*?)</w:{kind}>", p, re.S)]


class TrackRevise(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self.tmp.name)
        self.src = self.dir / "fixture-a.docx"
        build_docx(self.src)
        self.dst = self.dir / "fixture-a-revised.docx"

    def tearDown(self):
        self.tmp.cleanup()

    def spec(self, revisions=(), comments=()):
        return {"author": "Reviewer A", "initials": "R", "date": "2026-01-01T00:00:00Z",
                "revisions": list(revisions), "comments": list(comments)}

    def test_marks_only_the_characters_that_differ(self):
        proc = run(self.spec([{"paragraph": "00000001", "comment": "依據原文第二節。",
                               "changes": [{"old": "小組選定", "new": "小組評估"}]}]),
                   self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        p = para(part(self.dst, "word/document.xml"), "00000001")
        self.assertEqual(tracked(p, "del"), ["選定"])
        self.assertEqual(tracked(p, "ins"), ["評估"])
        self.assertEqual(accept_all(p), "小組評估甲案，並於下次會面說明甲案進度。")
        self.assertEqual(reject_all(p), "小組選定甲案，並於下次會面說明甲案進度。")

    def test_inserted_text_keeps_the_run_formatting(self):
        run(self.spec([{"paragraph": "00000001", "comment": "補上。",
                        "changes": [{"old": "下次會面說明", "new": "下次會面說明結果"}]}]), self.src, self.dst)
        p = para(part(self.dst, "word/document.xml"), "00000001")
        ins = re.search(r"<w:ins [^>]*>(.*?)</w:ins>", p, re.S).group(1)
        self.assertIn('<w:color w:val="0000FF"/>', ins)
        self.assertEqual(tracked(p, "del"), [])
        self.assertEqual(tracked(p, "ins"), ["結果"])

    def test_change_across_runs_keeps_each_runs_formatting_and_markers(self):
        proc = run(self.spec([{"paragraph": "00000002", "comment": "依據原文第三節。",
                               "changes": [{"old": "由 甲方負擔", "new": "由 乙方分擔"}]}]),
                   self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        p = para(part(self.dst, "word/document.xml"), "00000002")
        self.assertEqual(accept_all(p), "費用由 乙方分擔。")
        self.assertEqual(reject_all(p), "費用由 甲方負擔。")
        self.assertEqual(p.count('<w:proofErr w:type="spellStart"/>'), 1)
        self.assertEqual(p.count("<w:lastRenderedPageBreak/>"), 1)
        deleted_bold = re.search(r"<w:del [^>]*>(<w:r>(?:(?!</w:r>).)*甲(?:(?!</w:r>).)*</w:r>)</w:del>", p, re.S)
        self.assertIsNotNone(deleted_bold)
        self.assertIn("<w:b/>", deleted_bold.group(1))

    def test_entities_are_matched_unescaped_and_written_escaped(self):
        proc = run(self.spec([{"find": "R&D", "comment": "改為全名。",
                               "changes": [{"old": "R&D 團隊", "new": "R&D 研發團隊"}]}]), self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        xml = part(self.dst, "word/document.xml")
        p = para(xml, "00000003")
        self.assertEqual(accept_all(p), "R&D 研發團隊另行處理。")
        self.assertIn("R&amp;D", p)

    def test_each_revision_group_gets_a_comment_quoting_its_reason(self):
        run(self.spec([{"paragraph": "00000001", "comment": "依據原文第二節。",
                        "changes": [{"old": "選定", "new": "評估"}]}]), self.src, self.dst)
        xml = part(self.dst, "word/document.xml")
        comments = part(self.dst, "word/comments.xml")
        self.assertEqual(len(re.findall(r"<w:comment ", comments)), 1)
        self.assertIn("依據原文第二節。", comments)
        self.assertIn('w:author="Reviewer A"', comments)
        cid = re.search(r'<w:comment w:id="(\d+)"', comments).group(1)
        self.assertIn(f'<w:commentRangeStart w:id="{cid}"/>', xml)
        self.assertIn(f'<w:commentReference w:id="{cid}"/>', xml)
        self.assertIn("comments.xml", part(self.dst, "word/_rels/document.xml.rels"))
        self.assertIn("/word/comments.xml", part(self.dst, "[Content_Types].xml"))

    def test_whole_paragraph_comment_changes_no_text(self):
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "這段是否保留，請作者決定。"}]),
                   self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        p = para(part(self.dst, "word/document.xml"), "00000004")
        self.assertNotIn("<w:ins ", p)
        self.assertNotIn("<w:del ", p)
        self.assertIn("<w:commentRangeStart", p)
        self.assertEqual(text_of(p), "這段不需要修改。")

    def test_anchored_comment_covers_exactly_the_anchor(self):
        proc = run(self.spec(comments=[{"paragraph": "00000001", "anchor": "下次會面說明",
                                        "text": "這裡想請作者確認。"}]), self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        p = para(part(self.dst, "word/document.xml"), "00000001")
        self.assertNotIn("<w:ins ", p)
        self.assertNotIn("<w:del ", p)
        m = re.search(r'<w:commentRangeStart w:id="(\d+)"/>(.*?)<w:commentRangeEnd w:id="\1"/>', p, re.S)
        self.assertIsNotNone(m)
        self.assertEqual(text_of(m.group(2)), "下次會面說明")
        self.assertEqual(text_of(p), "小組選定甲案，並於下次會面說明甲案進度。")
        self.assertIn('<w:color w:val="0000FF"/>', m.group(2))

    def test_anchored_comment_across_runs_and_with_a_revision(self):
        proc = run(self.spec(
            revisions=[{"paragraph": "00000002", "comment": "依據原文第三節。",
                        "changes": [{"old": "負擔", "new": "分擔"}]}],
            comments=[{"paragraph": "00000002", "anchor": "由 甲方", "text": "主詞是否正確？"}]),
            self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        p = para(part(self.dst, "word/document.xml"), "00000002")
        self.assertEqual(accept_all(p), "費用由 甲方分擔。")
        self.assertEqual(reject_all(p), "費用由 甲方負擔。")
        comments = part(self.dst, "word/comments.xml")
        self.assertEqual(len(re.findall(r"<w:comment ", comments)), 2)
        cid = re.search(r'<w:comment w:id="(\d+)"[^>]*>(?:(?!</w:comment>).)*主詞是否正確', comments, re.S).group(1)
        m = re.search(rf'<w:commentRangeStart w:id="{cid}"/>(.*?)<w:commentRangeEnd w:id="{cid}"/>', p, re.S)
        self.assertEqual(text_of(m.group(1)), "由 甲方")
        self.assertIn("<w:b/>", m.group(1))

    def test_refuses_an_anchor_that_is_not_unique(self):
        proc = run(self.spec(comments=[{"paragraph": "00000001", "anchor": "甲案", "text": "x"}]),
                   self.src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("anchor", proc.stderr)
        self.assertFalse(self.dst.exists())

    def test_other_paragraphs_are_byte_identical(self):
        run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}]),
            self.src, self.dst)
        before, after = part(self.src, "word/document.xml"), part(self.dst, "word/document.xml")
        for pid in ("00000002", "00000003", "00000004"):
            self.assertEqual(para(before, pid), para(after, pid))

    def test_existing_comments_part_is_extended_not_duplicated(self):
        src = self.dir / "fixture-b.docx"
        build_docx(src, with_comments=True)
        dst = self.dir / "fixture-b-revised.docx"
        proc = run(self.spec([{"paragraph": "00000001", "comment": "新的註解。",
                               "changes": [{"old": "選定", "new": "評估"}]}]), src, dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        with zipfile.ZipFile(dst) as z:
            names = z.namelist()
        self.assertEqual(names.count("word/comments.xml"), 1)
        comments = part(dst, "word/comments.xml")
        self.assertIn("既有註解", comments)
        self.assertIn("新的註解。", comments)
        ids = re.findall(r'<w:comment w:id="(\d+)"', comments)
        self.assertEqual(len(ids), len(set(ids)))
        self.assertEqual(part(dst, "word/_rels/document.xml.rels").count("comments.xml"), 1)
        self.assertEqual(part(dst, "[Content_Types].xml").count("/word/comments.xml"), 1)

    def test_refuses_text_that_is_not_unique(self):
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "甲案", "new": "乙案"}]}]),
                   self.src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertFalse(self.dst.exists())

    def test_refuses_text_that_is_absent(self):
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x",
                               "changes": [{"old": "不存在的字串", "new": "y"}]}]), self.src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("not found", proc.stderr)
        self.assertFalse(self.dst.exists())

    def test_refuses_a_find_that_matches_several_paragraphs(self):
        proc = run(self.spec([{"find": "。", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}]),
                   self.src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertFalse(self.dst.exists())

    def test_refuses_to_overwrite_an_existing_output(self):
        self.dst.write_bytes(b"keep me")
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}]),
                   self.src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertEqual(self.dst.read_bytes(), b"keep me")

    def test_refuses_writing_onto_the_source(self):
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}]),
                   self.src, self.src)
        self.assertNotEqual(proc.returncode, 0)

    def test_requires_a_comment_for_every_revision_group(self):
        proc = run(self.spec([{"paragraph": "00000001", "changes": [{"old": "選定", "new": "評估"}]}]),
                   self.src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("every revision group needs a 'comment'", proc.stderr)
        self.assertFalse(self.dst.exists())

    def test_malformed_spec_is_refused_without_a_traceback(self):
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": 1, "new": "y"}]}]),
                   self.src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("refused:", proc.stderr)
        self.assertNotIn("Traceback", proc.stderr)
        self.assertFalse(self.dst.exists())

    def test_refuses_a_document_part_with_a_dtd(self):
        src = self.dir / "fixture-c.docx"
        build_docx(src)
        with zipfile.ZipFile(src) as z:
            parts = {n: z.read(n) for n in z.namelist()}
        doc = parts["word/document.xml"].decode()
        parts["word/document.xml"] = doc.replace("<w:document", '<!DOCTYPE d [<!ENTITY x "y">]><w:document', 1).encode()
        with zipfile.ZipFile(src, "w") as z:
            for n, data in parts.items():
                z.writestr(n, data)
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}]),
                   src, self.dir / "fixture-c-revised.docx")
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("DOCTYPE", proc.stderr)

    def test_source_file_is_unchanged(self):
        before = self.src.read_bytes()
        run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}]),
            self.src, self.dst)
        self.assertEqual(self.src.read_bytes(), before)

    # ---------- documents that already carry revisions, comments or text boxes ----------

    def docx(self, name, paras, extra=None, **kwargs):
        """A synthetic document with these paragraphs; `extra` replaces or adds parts."""
        path = self.dir / name
        build_docx(path, **kwargs)
        with zipfile.ZipFile(path) as z:
            parts = {n: z.read(n) for n in z.namelist()}
        parts["word/document.xml"] = document_xml(paras).encode()
        parts.update({k: v.encode() for k, v in (extra or {}).items()})
        with zipfile.ZipFile(path, "w") as z:
            for n, data in parts.items():
                z.writestr(n, data)
        return path

    OLD_INS = '<w:ins w:id="7" w:author="Earlier" w:date="2025-01-01T00:00:00Z"><w:r><w:t>舊增</w:t></w:r></w:ins>'
    OLD_DEL = ('<w:del w:id="8" w:author="Earlier" w:date="2025-01-01T00:00:00Z">'
               '<w:r><w:delText>舊刪</w:delText></w:r></w:del>')

    def test_revisions_elsewhere_in_the_document_do_not_block_the_edit(self):
        src = self.docx("a.docx", [PARAS[0], ("00000005", f"<w:r><w:t>前</w:t></w:r>{self.OLD_INS}{self.OLD_DEL}")])
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}],
                             [{"paragraph": "00000005", "text": "整段提問"}]), src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("1 insertions, 1 deletions, 2 comments", proc.stdout)
        p = para(part(self.dst, "word/document.xml"), "00000005")
        self.assertIn(self.OLD_INS, p)
        self.assertIn(self.OLD_DEL, p)

    def test_a_second_round_on_its_own_output(self):
        run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}]),
            self.src, self.dst)
        again = self.dir / "second.docx"
        proc = run(self.spec([{"paragraph": "00000004", "comment": "y", "changes": [{"old": "不需要", "new": "需要"}]}]),
                   self.dst, again)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(accept_all(para(part(again, "word/document.xml"), "00000004")), "這段需要修改。")

    def test_refuses_to_revise_a_paragraph_that_already_has_revisions(self):
        src = self.docx("a.docx", [("00000005", f"<w:r><w:t>前文</w:t></w:r>{self.OLD_INS}")])
        for spec in (self.spec([{"paragraph": "00000005", "comment": "x", "changes": [{"old": "前文", "new": "後文"}]}]),
                     self.spec(comments=[{"paragraph": "00000005", "anchor": "前文", "text": "x"}])):
            proc = run(spec, src, self.dst)
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("already holds tracked changes", proc.stderr)
            self.assertFalse(self.dst.exists())

    def test_a_tracked_paragraph_mark_is_not_a_revision_of_the_text(self):
        mark = '<w:pPr><w:rPr><w:ins w:id="7" w:author="Earlier" w:date="2025-01-01T00:00:00Z"/></w:rPr></w:pPr>'
        src = self.docx("a.docx", [("00000005", mark + "<w:r><w:t>這是前文。</w:t></w:r>"), PARAS[0]])
        proc = run(self.spec([{"paragraph": "00000005", "comment": "x", "changes": [{"old": "前", "new": "後"}]}]),
                   src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("1 insertions, 1 deletions", proc.stdout)

    def assert_comment_reachable(self, path, text):
        comments = part(path, "word/comments.xml")
        self.assertIn(text, comments)
        self.assertEqual(part(path, "word/_rels/document.xml.rels").count('Target="comments.xml"'), 1)
        self.assertEqual(part(path, "[Content_Types].xml").count('PartName="/word/comments.xml"'), 1)

    def test_a_comments_part_that_was_never_registered_gets_registered(self):
        existing = (f'<w:comments xmlns:w="{W}"><w:comment w:id="0" w:author="E"><w:p><w:r><w:t>舊</w:t></w:r></w:p>'
                    "</w:comment></w:comments>")
        src = self.docx("a.docx", PARAS, {"word/comments.xml": existing})
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "新註解"}]), src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assert_comment_reachable(self.dst, "新註解")

    def test_an_empty_comments_part_receives_the_comment(self):
        src = self.docx("a.docx", PARAS, {"word/comments.xml": f'<w:comments xmlns:w="{W}"/>'}, with_comments=True)
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "新註解"}]), src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assert_comment_reachable(self.dst, "新註解")

    def test_a_comments_part_with_another_prefix_is_refused(self):
        src = self.docx("a.docx", PARAS, {"word/comments.xml": f'<x:comments xmlns:x="{W}"></x:comments>'},
                        with_comments=True)
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "新註解"}]), src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("comment", proc.stderr)
        self.assertFalse(self.dst.exists())

    def test_text_inserted_between_two_runs_takes_the_format_on_its_left(self):
        src = self.docx("a.docx", [("00000005", f"<w:r>{BOLD}<w:t>Title</w:t></w:r><w:r><w:t> page</w:t></w:r>")])
        proc = run(self.spec([{"paragraph": "00000005", "comment": "x", "changes": [{"old": "Title", "new": "Titles"}]}]),
                   src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        ins = re.search(r"<w:ins [^>]*>(.*?)</w:ins>", part(self.dst, "word/document.xml"), re.S).group(1)
        self.assertIn("<w:b/>", ins)

    def test_text_inserted_before_a_link_stays_outside_the_link(self):
        src = self.docx("a.docx", [("00000005", '<w:r><w:t xml:space="preserve">see </w:t></w:r>'
                                    '<w:hyperlink w:anchor="x"><w:r><w:t>link</w:t></w:r></w:hyperlink>')])
        proc = run(self.spec([{"paragraph": "00000005", "comment": "x",
                               "changes": [{"old": "see ", "new": "see the "}]}]), src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        p = para(part(self.dst, "word/document.xml"), "00000005")
        self.assertEqual(accept_all(p), "see the link")
        self.assertNotIn("<w:ins ", re.search(r"<w:hyperlink.*?</w:hyperlink>", p, re.S).group(0))

    def test_insertion_at_the_start_and_at_the_end_of_a_paragraph(self):
        proc = run(self.spec([{"paragraph": "00000004", "comment": "x",
                               "changes": [{"old": "這段", "new": "也這段"}, {"old": "修改。", "new": "修改。了"}]}]),
                   self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        p = para(part(self.dst, "word/document.xml"), "00000004")
        self.assertEqual(accept_all(p), "也這段不需要修改。了")
        self.assertEqual(tracked(p, "ins"), ["也", "了"])

    def test_inserted_text_does_not_copy_an_earlier_format_revision(self):
        rpr = ('<w:rPr><w:b/><w:rPrChange w:id="3" w:author="Earlier" w:date="2025-01-01T00:00:00Z">'
               "<w:rPr/></w:rPrChange></w:rPr>")
        src = self.docx("a.docx", [("00000005", f"<w:r>{rpr}<w:t>甲乙丙</w:t></w:r>")])
        proc = run(self.spec([{"paragraph": "00000005", "comment": "x", "changes": [{"old": "乙", "new": "丁"}]}]),
                   src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        ins = re.search(r"<w:ins [^>]*>(.*?)</w:ins>", part(self.dst, "word/document.xml"), re.S).group(1)
        self.assertIn("<w:b/>", ins)
        self.assertNotIn("rPrChange", ins)

    def test_a_paragraph_with_a_text_box_is_refused(self):
        box = ("<w:r><w:pict><w:txbxContent><w:p w14:paraId=\"00000007\"><w:r><w:t>框內</w:t></w:r></w:p>"
               "</w:txbxContent></w:pict></w:r>")
        src = self.docx("a.docx", [("00000005", f"<w:r><w:t>框前</w:t></w:r>{box}<w:r><w:t>框後</w:t></w:r>"), PARAS[3]])
        for target in ("00000005", "00000007"):
            proc = run(self.spec(comments=[{"paragraph": target, "text": "x"}]), src, self.dst)
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("text box", proc.stderr)
            self.assertFalse(self.dst.exists())
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "x"}]), src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)

    def test_an_empty_paragraph_does_not_borrow_the_next_one(self):
        src = self.docx("a.docx", PARAS)
        doc = part(src, "word/document.xml").replace("<w:body>", '<w:body><w:p w14:paraId="00000009" w:rsidR="00A1"/>')
        src = self.docx("b.docx", PARAS, {"word/document.xml": doc})
        proc = run(self.spec(comments=[{"paragraph": "00000009", "text": "x"}]), src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertFalse(self.dst.exists())
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}]),
                   src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)

    def test_two_words_can_trade_places(self):
        src = self.docx("a.docx", [("00000005", "<w:r><w:t>甲在前，乙在後</w:t></w:r>")])
        proc = run(self.spec([{"paragraph": "00000005", "comment": "x",
                               "changes": [{"old": "甲", "new": "乙"}, {"old": "乙", "new": "甲"}]}]), src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(accept_all(para(part(self.dst, "word/document.xml"), "00000005")), "乙在前，甲在後")

    def test_a_file_next_to_the_output_is_left_alone(self):
        neighbour = pathlib.Path(str(self.dst) + ".tmp")
        neighbour.write_text("keep me")
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "x"}]), self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(neighbour.read_text(), "keep me")

    def test_write_errors_and_control_characters_are_refused_without_a_traceback(self):
        spec = self.spec(comments=[{"paragraph": "00000004", "text": "x"}])
        spec_path = self.dir / "s.json"
        spec_path.write_text(json.dumps(spec), encoding="utf-8")
        nowhere = subprocess.run(["python3", str(SCRIPT), str(spec_path), str(self.src),
                                  str(self.dir / "missing" / "out.docx")], capture_output=True, text=True, timeout=30)
        control = run(self.spec(comments=[{"paragraph": "00000004", "text": "a\x0bb"}]), self.src, self.dst)
        for proc in (nowhere, control):
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("refused:", proc.stderr)
            self.assertNotIn("Traceback", proc.stderr)
        self.assertFalse(self.dst.exists())

    def test_refuses_a_package_that_expands_beyond_the_limit(self):
        src = self.dir / "big.docx"
        build_docx(src)
        with zipfile.ZipFile(src, "a", zipfile.ZIP_DEFLATED) as z:
            with z.open("word/media/zeros.bin", "w", force_zip64=True) as f:
                for _ in range(520):
                    f.write(b"\0" * (1 << 20))
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "x"}]), src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("uncompressed", proc.stderr)
        self.assertFalse(self.dst.exists())

    # ---------- order, placement and registration (second review) ----------

    def test_two_insertions_at_one_point_follow_the_text_not_the_spec(self):
        src = self.docx("a.docx", [("00000005", "<w:r><w:t>甲與乙差異</w:t></w:r>")])
        changes = [{"old": "差異", "new": "的差異"}, {"old": "乙", "new": "乙組"}]
        one_group = [{"paragraph": "00000005", "comment": "x", "changes": changes}]
        two_groups = [{"paragraph": "00000005", "comment": "x", "changes": [c]} for c in changes]
        for number, revisions in enumerate((one_group, two_groups)):
            dst = self.dir / f"out{number}.docx"
            proc = run(self.spec(revisions), src, dst)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            p = para(part(dst, "word/document.xml"), "00000005")
            self.assertEqual(accept_all(p), "甲與乙組的差異")
            self.assertEqual(reject_all(p), "甲與乙差異")
            last_mark = max(m.end() for m in re.finditer(r"</w:ins>", p))
            self.assertLessEqual(last_mark, max(m.start() for m in re.finditer("<w:commentRangeEnd", p)),
                            "every insertion is inside a comment range")

    def test_whole_paragraph_comment_stays_behind_the_paragraph_properties(self):
        for number, ppr in enumerate(("<w:pPr/>", "\n  <w:pPr/>", '\n  <w:pPr>\n<w:jc w:val="center"/></w:pPr>',
                                      "<!-- <w:p> --><w:pPr />")):
            src = self.docx("a.docx", [("00000005", f"{ppr}<w:r><w:t>abc</w:t></w:r>"), PARAS[0]])
            dst = self.dir / f"out{number}.docx"
            proc = run(self.spec(comments=[{"paragraph": "00000005", "text": "x"}]), src, dst)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            p = para(part(dst, "word/document.xml"), "00000005")
            self.assertLess(p.rindex("pPr"), p.index("<w:commentRangeStart"), p)

    def test_registration_is_recognised_however_it_is_written(self):
        src = self.dir / "a.docx"
        build_docx(src, with_comments=True)
        rels, types = part(src, "word/_rels/document.xml.rels"), part(src, "[Content_Types].xml")
        variants = [(rels.replace('"', "'"), types), (rels.replace("<Relationship ", "<Relationship\n  "), types),
                    (rels, types.replace('"', "'")), (rels, types.replace("<Override ", "<Override\n"))]
        for number, (new_rels, new_types) in enumerate(variants):
            changed = self.docx(f"v{number}.docx", PARAS, {"word/_rels/document.xml.rels": new_rels,
                                                           "[Content_Types].xml": new_types}, with_comments=True)
            dst = self.dir / f"out{number}.docx"
            proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "x"}]), changed, dst)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            self.assertEqual(part(dst, "word/_rels/document.xml.rels"), new_rels)
            self.assertEqual(part(dst, "[Content_Types].xml"), new_types)

    def test_a_new_relationship_id_is_not_taken_already(self):
        src = self.dir / "a.docx"
        build_docx(src)
        rels = part(src, "word/_rels/document.xml.rels").replace('"', "'")
        src = self.docx("b.docx", PARAS, {"word/_rels/document.xml.rels": rels})
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "x"}]), src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        ids = re.findall(r"""\sId=["']([^"']+)""", part(self.dst, "word/_rels/document.xml.rels"))
        self.assertEqual(len(ids), 2)
        self.assertEqual(len(set(ids)), 2)

    def test_refuses_a_change_inside_a_simple_field(self):
        src = self.docx("a.docx", [("00000005", '<w:r><w:t>ab</w:t></w:r><w:fldSimple w:instr="REF x">'
                                    "<w:r><w:t>9</w:t></w:r></w:fldSimple>")])
        proc = run(self.spec([{"paragraph": "00000005", "comment": "x", "changes": [{"old": "ab9", "new": "ab8"}]}]),
                   src, self.dst)
        self.assertNotEqual(proc.returncode, 0)
        self.assertIn("field", proc.stderr)

    def test_a_misspelled_or_empty_spec_is_refused(self):
        good = {"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}
        for spec in ({"author": "A", "revision": [good]}, {"author": "A"},
                     self.spec([dict(good, reason="y")]), self.spec(comments=[{"paragraph": "00000004", "txt": "x"}]),
                     self.spec([dict(good, changes=[{"old": "選定", "new": "評估", "note": "z"}])])):
            proc = run(spec, self.src, self.dst)
            self.assertNotEqual(proc.returncode, 0, spec)
            self.assertIn("refused:", proc.stderr)
            self.assertFalse(self.dst.exists())

    def test_find_means_the_original_text_even_after_a_revision(self):
        proc = run(self.spec([{"paragraph": "00000001", "comment": "x", "changes": [{"old": "選定", "new": "評估"}]}],
                             [{"find": "小組選定甲案", "text": "整段提問"}]), self.src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertIn("整段提問", part(self.dst, "word/comments.xml"))

    def test_every_xml_part_is_checked(self):
        for number, styles in enumerate(('<!DOCTYPE x [<!ENTITY a "b">]><styles/>', "<broken")):
            src = self.docx(f"s{number}.docx", PARAS, {"word/styles.xml": styles})
            proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "x"}]), src, self.dst)
            self.assertNotEqual(proc.returncode, 0)
            self.assertIn("word/styles.xml", proc.stderr)
            self.assertFalse(self.dst.exists())

    # ---------- overlapping text and unusual XML (third review) ----------

    def refused(self, spec, src, *words):
        proc = run(spec, src, self.dst)
        self.assertNotEqual(proc.returncode, 0, proc.stdout)
        self.assertIn("refused:", proc.stderr)
        for word in words:
            self.assertIn(word, proc.stderr)
        self.assertFalse(self.dst.exists())

    def test_changes_that_share_old_text_are_refused(self):
        src = self.docx("a.docx", [("00000005", "<w:r><w:t>這是是錯的</w:t></w:r>")])
        changes = [{"old": "是是", "new": "是"}, {"old": "是錯", "new": "不是錯"}]
        self.refused(self.spec([{"paragraph": "00000005", "comment": "x", "changes": changes}]), src, "join them")
        self.refused(self.spec([{"paragraph": "00000005", "comment": "x", "changes": [c]} for c in changes]), src)

    def test_overlapping_occurrences_are_counted(self):
        src = self.docx("a.docx", [("00000005", "<w:r><w:t>哈哈哈，好</w:t></w:r>")])
        self.refused(self.spec([{"paragraph": "00000005", "comment": "x", "changes": [{"old": "哈哈", "new": "呵哈"}]}]),
                     src, "2 matches")
        self.refused(self.spec(comments=[{"paragraph": "00000005", "anchor": "哈哈", "text": "x"}]), src, "2 matches")

    def test_line_breaks_inside_tags_never_misplace_a_mark(self):
        src = self.docx("a.docx", [("00000005", '<w:r\n w:rsidR="1"><w:t>甲乙</w:t></w:r><w:r><w:t>丙丁戊己</w:t></w:r>')])
        for anchor in ("丙丁", "丁戊", "戊己"):
            self.refused(self.spec(comments=[{"paragraph": "00000005", "anchor": anchor, "text": "x"}]), src)
        self.refused(self.spec([{"paragraph": "00000005", "comment": "x", "changes": [{"old": "丙", "new": "X"}]}]), src)

    def test_a_revision_is_never_nested_however_the_earlier_one_is_written(self):
        for number, tag in enumerate(('<w:ins\n w:id="7" w:author="E">', '<w:ins w:id="7" w:author="E/>F">')):
            src = self.docx(f"a{number}.docx", [("00000005", f"<w:r><w:t>前</w:t></w:r>{tag}<w:r><w:t>甲</w:t></w:r></w:ins>")])
            self.refused(self.spec([{"paragraph": "00000005", "comment": "x", "changes": [{"old": "甲", "new": "X"}]}]), src)

    def test_a_new_comment_id_is_free_however_the_others_are_quoted(self):
        for number, attribute in enumerate(("w:id='1'", 'w:id = "1"', 'w:id="2147483647"')):
            existing = f'<w:comments xmlns:w="{W}"><w:comment {attribute} w:author="E"><w:p/></w:comment></w:comments>'
            src = self.docx(f"a{number}.docx", PARAS, {"word/comments.xml": existing}, with_comments=True)
            dst = self.dir / f"out{number}.docx"
            proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "x"}]), src, dst)
            self.assertEqual(proc.returncode, 0, proc.stderr)
            ids = [int(i) for i in re.findall(r"""<w:comment w:id\s*=\s*["'](\d+)""", part(dst, "word/comments.xml"))]
            self.assertEqual(len(set(ids)), 2, ids)
            self.assertLess(min(ids), 2**31 - 1)

    def test_encodings(self):
        latin = f'<?xml version="1.0" encoding="ISO-8859-1"?><w:comments xmlns:w="{W}"></w:comments>'
        src = self.docx("a.docx", PARAS, {"word/comments.xml": latin}, with_comments=True)
        self.refused(self.spec(comments=[{"paragraph": "00000004", "text": "註解"}]), src, "ISO-8859-1")
        src = self.docx("b.docx", PARAS, {"customXml/item1.xml": '<?xml version="1.0" encoding="gb2312"?><a/>'})
        proc = run(self.spec(comments=[{"paragraph": "00000004", "text": "註解"}]), src, self.dst)
        self.assertEqual(proc.returncode, 0, proc.stderr)

    def test_ambiguous_target_and_bad_date_are_refused(self):
        self.refused(self.spec(comments=[{"paragraph": "00000004", "find": "小組", "text": "x"}]), self.src, "not both")
        for date in ("昨天", '2026-01-01T00:00:00Z" w:foo="1'):
            self.refused(dict(self.spec(comments=[{"paragraph": "00000004", "text": "x"}]), date=date), self.src, "date")


if __name__ == "__main__":
    unittest.main()
