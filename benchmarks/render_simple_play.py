"""Produce the phone-sized field guide from its maintained Markdown source."""
import re
import sys
from pathlib import Path
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.enums import TA_LEFT
from reportlab.lib.styles import ParagraphStyle
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import SimpleDocTemplate, Paragraph, PageBreak

ROOT = Path(__file__).resolve().parents[1]
fonts = Path("/usr/share/fonts/truetype/dejavu")
for name, filename in [("DerbySans","DejaVuSans.ttf"),("DerbyBold","DejaVuSans-Bold.ttf"),
                       ("DerbyTitle","DejaVuSerif.ttf")]:
    pdfmetrics.registerFont(TTFont(name,str(fonts/filename)))
pdfmetrics.registerFontFamily("DerbySans",normal="DerbySans",bold="DerbyBold")
green = colors.HexColor("#164637")
ink = colors.HexColor("#202c26")
yellow = colors.HexColor("#a96839")
def style(name, family, size, leading, color, after):
    return ParagraphStyle(name, fontName=family, fontSize=size, leading=leading,
                          textColor=color, spaceAfter=after, alignment=TA_LEFT)
title=style("heading","DerbyTitle",24,29,green,14)
body=style("text","DerbySans",11.2,16.5,ink,11)
def rich(s):
    return re.sub(r'\*\*(.+?)\*\*',r'<b>\1</b>',escape(s))
def decorate(c,doc):
    c.saveState()
    w,h=c._pagesize
    c.setFont("DerbyBold",9)
    c.setFillColor(green)
    c.drawString(30,h-26,"KLASSISK DERBY")
    c.setFont("DerbySans",9)
    c.drawRightString(w-30,h-26,"Three-player strategy guide")
    c.setStrokeColor(yellow)
    c.line(30,h-35,w-30,h-35)
    c.setFillColor(ink)
    c.setFont("DerbySans",8)
    c.drawString(30,20,"Danish 2023 edition  /  Ten-race game")
    c.drawRightString(w-30,20,str(doc.page))
    c.restoreState()
story=[]
for block in (ROOT/"research/SIMPLE_PLAY.md").read_text().strip().split("\n\n"):
    if block.startswith("# "): continue
    if block.startswith("## "):
        if story: story.append(PageBreak())
        story.append(Paragraph(rich(block[3:]),title))
    else: story.append(Paragraph(rich(block),body))
doc=SimpleDocTemplate(sys.argv[1],pagesize=(449,775),leftMargin=26,rightMargin=26,topMargin=49,bottomMargin=35,
                      title="A practical strategy for three-player Klassisk Derby", author="Klassisk Derby research")
doc.build(story,onFirstPage=decorate,onLaterPages=decorate)
