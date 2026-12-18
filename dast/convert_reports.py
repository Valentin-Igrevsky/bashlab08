"""Convert every ZAP alert instance, preserving risk, CWE, URL and parameter."""
import json
from pathlib import Path
import sys
from odf.opendocument import OpenDocumentText
from odf.text import H, P
from openpyxl import Workbook

def main(path):
    source = Path(path)
    data = json.loads(source.read_text())
    doc = OpenDocumentText()
    doc.text.addElement(H(outlinelevel=1, text='OWASP ZAP DAST Report'))
    doc.text.addElement(P(text=f"Generated: {data.get('@generated', '')}"))
    wb = Workbook()
    ws = wb.active
    ws.title = 'Alerts'
    ws.append(['Alert', 'Risk', 'CWE', 'URL', 'Parameter', 'Description', 'Solution'])
    for site in data.get('site', []):
        for a in site.get('alerts', []):
            doc.text.addElement(H(outlinelevel=2, text=f"{a['name']} [{a['riskdesc']}] CWE-{a.get('cweid', '')}"))
            doc.text.addElement(P(text=a.get('desc', '')))
            doc.text.addElement(P(text=a.get('solution', '')))
            for i in a.get('instances', [{}]):
                values = [a['name'], a['riskdesc'], a.get('cweid', ''), i.get('uri', ''), i.get('param', ''), a.get('desc', ''), a.get('solution', '')]
                # Avoid spreadsheet formula evaluation on scanned input.
                ws.append(["'"+v if isinstance(v,str) and v.startswith(('=', '+', '-', '@')) else v for v in values])
                doc.text.addElement(P(text=f"{i.get('uri', '')} | {i.get('param', '')}"))
    ws.freeze_panes = 'A2'
    ws.auto_filter.ref = ws.dimensions
    doc.save(str(source.with_suffix('.odt')))
    wb.save(source.with_suffix('.xlsx'))
    print(f'Converted {ws.max_row-1} alert instances')

if __name__ == '__main__':
    main(sys.argv[1])
