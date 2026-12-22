import sys
from pathlib import Path
from zipfile import ZipFile
from xml.etree import ElementTree
from docx import Document
from openpyxl import load_workbook
from pptx import Presentation

root = Path(sys.argv[1])
for ext in ("docx", "xlsx", "pptx"):
    with ZipFile(root / f"fixture.{ext}") as z:
        assert z.testzip() is None
        assert "[Content_Types].xml" in z.namelist()
        assert "_rels/.rels" in z.namelist()
        for name in z.namelist():
            if name.endswith((".xml", ".rels")):
                ElementTree.fromstring(z.read(name))
        assert not any("vbaProject" in name for name in z.namelist())
d = Document(root / "fixture.docx")
assert d.paragraphs[0].text == "Kimya & Ölçüm"
assert d.paragraphs[0].style.name == "Title"
assert d.paragraphs[1].text == "Sonuç"
assert "Numune <A>" in d.paragraphs[2].text
w = load_workbook(root / "fixture.xlsx")
assert w.sheetnames == ["Ölçüm", "İkinci"]
s = w["Ölçüm"]
assert s["B2"].value == 12.75 and s["B2"].data_type == "n"
assert s["C2"].value is True and s["C3"].value is False
assert s["D2"].value == "=1+1" and s["D2"].data_type == "s"
assert s.freeze_panes == "A2" and w["İkinci"]["A2"].value == 42
assert s["E2"].value == "=B2*2" and s["E2"].data_type == "f"
assert s["E3"].value == "=SUM(B2:B3)"
assert w.calculation.fullCalcOnLoad
assert len(s._charts) == 1 and len(s._charts[0].series) == 2
assert s._charts[0].series[0].val.numRef.f == "'Ölçüm'!$B$2:$B$3"
assert s._charts[0].series[1].val.numRef.f == "'Ölçüm'!$E$2:$E$3"
assert s._charts[0].series[0].cat.strRef.strCache.pt[0].v == "A"
assert len(w["İkinci"]._charts) == 1
assert type(w["İkinci"]._charts[0]).__name__ == "LineChart"
assert load_workbook(root / "fixture.xlsx", data_only=True)["Ölçüm"]["E2"].value is None
p = Presentation(root / "fixture.pptx")
assert len(p.slides) == 2
assert p.slides[0].shapes[0].text == "Kimya & analiz"
assert "Numune <A>" in p.slides[0].shapes[1].text
assert p.slides[1].shapes[0].text == "Sonuç"
print("Independent Office readers, XML and ZIP CRC validation passed.")

assert 'w:type="page"' in d.paragraphs[3]._p.xml
assert s.auto_filter.ref == "A1:E3"
assert p.slides[0].shapes[-1].text == "Kaynak A"
