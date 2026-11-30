"""Recalculate the field guide spreadsheet and check 32 choices in a real Calc engine."""
import itertools
from pathlib import Path
import sys
import subprocess
import tempfile
from fractions import Fraction as F

import openpyxl
from openpyxl.utils import get_column_letter

ROOT=Path(__file__).resolve().parents[1]
sets=[((0,2,0),7000,0,1,(40000,20000)),((2,1,0),60000,1,1,(40000,9999)),
      ((1,1,1),50000,1,0,(10520,0)),((0,0,0),6000,1,1,(9900,10000)),
      ((0,1,0),50000,1,1,(200000,8700)),((3,3,4),50000,1,1,(10000,123450)),
      ((1,1,0),0,0,0,(1,12300)),((3,4,0),6100,0,1,(100,100000))]
def returns(shares,pot,base,delta):
    div=[pot*s//1000*100 if pot>=10000 else 0 for s in shares]
    highest=max(shares);n=shares.count(highest)
    left=pot-sum(div)
    money=[F(b+d)+ (F(left,n) if highest and s==highest else 0) for b,d,s in zip(base,div,shares)]
    money[0]+=delta
    return money[0], F(1,money.count(max(money))) if money[0]==max(money) else F(0)
with tempfile.TemporaryDirectory() as tmp:
    folder=Path(tmp);out=folder/'out';out.mkdir();initial=folder/'template.xlsx'
    subprocess.run([sys.executable, str(ROOT/'benchmarks/simple_settlement_sheet.py'),str(initial)],check=True)
    files=[]
    for i,(shares,cash,available,coupon,pots) in enumerate(sets):
        b=openpyxl.load_workbook(initial);s=b.worksheets[0]
        for j,n in enumerate(shares):s.cell(5,j+2,n)
        for row,k in [(6,cash),(7,available),(8,coupon)]:s.cell(row,2,k)
        for j,n in enumerate(pots):s.cell(11+j,3,n)
        name=folder/f"case{i}.xlsx";b.save(name);files.append(name)
    subprocess.run(["soffice",f"-env:UserInstallation={(folder/'profile').as_uri()}","--headless","--convert-to","xlsx","--outdir",str(out),*map(str,files)],check=True)
    for i,(shares,cash,available,coupon,pots) in enumerate(sets):
        s=openpyxl.load_workbook(out/files[i].name,data_only=True).worksheets[0]
        assert s['B27'].value=='Yes', (i,s['B27'].value)
        for j,(change,delta,legal) in enumerate([(0,0,True),(1,-6000,sum(shares)<10 and cash>=6000),(-1,6000,shares[0]>0),(0,coupon*5000,available and cash>=50000)]):
            row=j+21
            assert (s.cell(row,2).value=='Yes')==bool(legal)
            if legal:
                ss=[*shares];ss[0]+=change
                parts=[returns(ss,p,[49000,10000,0],delta) for p in pots]
                for col,sel in [(3,1),(4,0)]:
                    expected=sum(w*z[sel] for w,z in zip([F(3,5),F(2,5)],parts))
                    assert abs(s.cell(row,col).value-float(expected))<1e-6,(i,j,col,s.cell(row,col).value,expected)
        valid=[r for r in range(21,25) if s.cell(r,2).value=='Yes']
        best=max((s.cell(r,3).value,s.cell(r,4).value) for r in valid)
        assert all((s.cell(r,5).value=='Best')==((s.cell(r,3).value,s.cell(r,4).value)==best) for r in valid)
    if len(sys.argv)>1:
        import shutil
        shutil.copyfile(out/files[0].name, sys.argv[1])
print("Eight recalculated workbooks, 32 decision rows, probability, wealth and legal winners checked.")
