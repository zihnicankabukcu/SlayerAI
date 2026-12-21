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
p = Presentation(root / "fixture.pptx")
assert len(p.slides) == 2
assert p.slides[0].shapes[0].text == "Kimya & analiz"
assert "Numune <A>" in p.slides[0].shapes[1].text
assert p.slides[1].shapes[0].text == "Sonuç"
print("Independent Office readers, XML and ZIP CRC validation passed.")
