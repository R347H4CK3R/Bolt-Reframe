"""Generate only a tiny synthetic OOXML file for offline Space acceptance."""
from pathlib import Path
import sys
from zipfile import ZIP_STORED, ZipFile, ZipInfo

out = Path(sys.argv[1])
entries = {
    "[Content_Types].xml": '<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/></Types>',
    "_rels/.rels": '<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/></Relationships>',
    "word/document.xml": '<?xml version="1.0" encoding="UTF-8"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>Bolt offline Office fixture content</w:t></w:r></w:p><w:sectPr/></w:body></w:document>',
}
with ZipFile(out, "x") as z:
    for name, contents in entries.items():
        info = ZipInfo(name, date_time=(2025, 1, 1, 0, 0, 0))
        info.compress_type = ZIP_STORED
        z.writestr(info, contents.encode("utf-8"))
