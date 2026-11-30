"""Typeset the purchasing study and its decision tables."""
import re
import sys
from pathlib import Path
from xml.sax.saxutils import escape
from reportlab.lib import colors
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import SimpleDocTemplate, Paragraph, PageBreak, Table,TableStyle,Spacer

root=Path(__file__).resolve().parents[1]
fonts=Path('/usr/share/fonts/truetype/dejavu')
for name,f in [('Sans','DejaVuSans.ttf'),('SansBold','DejaVuSans-Bold.ttf'),('Serif','DejaVuSerif.ttf')]:
    pdfmetrics.registerFont(TTFont(name,str(fonts/f)))
pdfmetrics.registerFontFamily("Sans",normal="Sans",bold="SansBold")
green=colors.HexColor('#164637')
def style(name,face,size,leading,after):
    return ParagraphStyle(name,fontName=face,fontSize=size,leading=leading,spaceAfter=after,textColor=green if name=='heading' else colors.HexColor('#202e27'))
heading=style('heading','Serif',21,27,11)
body=style('body','Sans',10.25,15,8)
cell=style('cell','Sans',9.2,13.5,0)
def rich(s):
    s=re.sub(r'\[([^\]]+)\]\([^)]+\)',r'\1',s)
    return re.sub(r'\*\*(.+?)\*\*',r'<b>\1</b>',escape(s))
story=[]
for block in (root/'research/PURCHASE_CHOICES.md').read_text().strip().split('\n\n'):
    if block.startswith('# '):continue
    if block.startswith('## '):
        if story:story.append(PageBreak())
        story.append(Paragraph(rich(block[3:]),heading))
    elif block.startswith('|'):
        data=[[Paragraph(('<b>'+rich(s)+'</b>') if i==0 else rich(s),cell) for s in row.strip('|').split('|')] for i,row in enumerate(block.splitlines()) if i!=1]
        widths={2:[150,368],3:[148,188,182],4:[203,93,112,110]}[len(data[0])]
        t=Table(data,colWidths=widths,repeatRows=1,hAlign='LEFT')
        t.setStyle(TableStyle([('VALIGN',(0,0),(-1,-1),'TOP'),('BACKGROUND',(0,0),(-1,0),'#DCE9E1'),('ROWBACKGROUNDS',(0,1),(-1,-1),['#F4F6F3','#FFFFFF']),('BOTTOMPADDING',(0,0),(-1,-1),6),('TOPPADDING',(0,0),(-1,-1),6)]))
        story.extend([t,Spacer(1,10)])
    else:story.append(Paragraph(rich(block),body))
def page(c,d):
    c.saveState();c.setFillColor(green);c.setFont('SansBold',9);c.drawString(37,812,'KLASSISK DERBY')
    c.setFont('Sans',9);c.drawRightString(556,812,'Purchasing strategy  /  Three stables')
    c.setStrokeColor('#B78257');c.line(37,801,556,801);c.drawRightString(556,21,str(d.page));c.restoreState()
doc=SimpleDocTemplate(sys.argv[1],pagesize=A4,leftMargin=32,rightMargin=32,topMargin=51,bottomMargin=35,title="Buying in three-player Klassisk Derby")
doc.build(story,onFirstPage=page,onLaterPages=page)
