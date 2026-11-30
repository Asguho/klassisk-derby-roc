"""Build the two-finish worksheet for a solvent player's last bank transaction."""
import csv
from fractions import Fraction
from pathlib import Path
import sys
import xlsxwriter

book=xlsxwriter.Workbook(sys.argv[1])
sheet=book.add_worksheet("My last move")
calc=book.add_worksheet("How it settles")
def fmt(**opts): return book.add_format(opts)
header=fmt(bold=True,font_color="#ffffff",bg_color="#214B3C",valign="vcenter",text_wrap=True)
title=fmt(bold=True,font_size=18,font_color="#214B3C")
input_num=fmt(bg_color="#FFF0C2",num_format='#,##0.##')
input_pct=fmt(bg_color="#FFF0C2",num_format='0.0%')
money=fmt(num_format='#,##0.00;[Red](#,##0.00);0')
pct=fmt(num_format='0.00%')
note=fmt(text_wrap=True,valign="vcenter",font_color="#37463D")
sheet.set_column("A:A",36);sheet.set_column("B:D",17);sheet.set_column("E:E",18)
sheet.merge_range("A1:E1","Would buying a share win the game?",title)
sheet.merge_range("A2:E2","Edit the gold cells. This is your last opportunity to trade. Assume three surviving stables, fixed holdings afterward, and two possible finishes. Enter their combined probabilities as 100%.",note)
sheet.set_row(1,43)
sheet.write_row("A4",["Before the choice","Your stable","Rival 1","Rival 2"],header)
sheet.write("A5","Shares held now");sheet.write_row("B5",[0,2,0],input_num)
sheet.write("A6","Your cash available to pay now");sheet.write_number("B6",7000,input_num)
sheet.write("A7","50,000 bond available? (1/0)");sheet.write_number("B7",0,input_num)
sheet.write("A8","Bond coupon paid this race? (1/0)");sheet.write_number("B8",1,input_num)
sheet.write_row("A10",["Finish","Probability","Final pot (kr.)"],header)
sheet.write("A11","A");sheet.write("A12","B");sheet.write("B11",.6,input_pct);sheet.write("B12",.4,input_pct);sheet.write("C11",40000,input_num);sheet.write("C12",20000,input_num)
sheet.write_row("A14",["Before the Toto distribution","Your stable (kr.)","Rival 1 (kr.)","Rival 2 (kr.)"],header)
for r in (15,16):
    sheet.write(f"A{r}","Estate in finish "+("A" if r==15 else "B"))
    sheet.write_row(f"B{r}",[49000,10000,0],input_num)
sheet.merge_range("A18:E18","Use net estates if you pass: add cash, horses, companies, bonds and prizes. Deduct debts and include existing bets and fees. Put the resulting pot for each finish above. Exclude Toto dividends and the cost of the proposed move.",note)
sheet.set_row(17,49)
sheet.write_row("A20",["Last transaction","Affordable / in stock","Win chance","Mean wealth (kr.)","Best among rows"],header)
sheet.set_row(19,34)
sheet.write("A27","Inputs valid?")
sheet.write_formula("B27",'=IF(AND(COUNT(B5:D5)=3,SUM(B5:D5)<=10,MIN(B5:D5)>=0,SUMPRODUCT(--(MOD(B5:D5,1)=0))=3,COUNT(B6:B8)=3,B6>=0,OR(B7=0,B7=1),OR(B8=0,B8=1),COUNT(B11:C12)=4,MIN(B11:B12)>=0,ABS(SUM(B11:B12)-1)<0.0000001,MIN(C11:C12)>=0,COUNT(B15:D16)=6),"Yes","Check gold cells")')
sheet.merge_range("A29:E29","Equal win chances are ranked by expected final wealth. Only the four displayed bank transactions are compared. Best on this sheet applies when you are allowed to make the trade and these finishes and probabilities apply to every choice.",note)
sheet.set_row(28,49)
sheet.merge_range("A30:E30","Assumed settlement: holdings of ten shares maximum, no forced sales or intervening distribution. At 10,000 kr. or more, round each holder's ordinary payment down to 100 kr. The largest positive holder(s) split the rest, including at smaller pots.",note)
sheet.set_row(29,49);sheet.freeze_panes(4,1)
sheet.data_validation("B5:D5",dict(validate="integer",criteria="between",minimum=0,maximum=10))
for r in (7,8):
    sheet.data_validation(f"B{r}",dict(validate="list",source=[0,1]))
sheet.data_validation("B11:B12",dict(validate="decimal",criteria="between",minimum=0,maximum=1))
calc.set_column("A:A",19);calc.set_column("B:M",12);calc.set_column("N:S",16)
calc.write_row("A1",["Move","Finish","Pot","Your shares","Rival 1 shares","Rival 2 shares","Your dividend","Rival 1 div.","Rival 2 div.","Residual","Max shares","Co-leaders","Cash change","Your estate","Rival 1 estate","Rival 2 estate","Your utility"],header);calc.set_row(0,34)
ref="'My last move'!"
for a,(label,ds,change,legal) in enumerate([
    ("Pass",0,"0","TRUE()"),("Buy one share",1,"-6000","AND(B6>=6000,SUM(B5:D5)<10)"),
    ("Sell one share",-1,"6000","B5>0"),("Buy the large bond",0,f"5000*{ref}$B$8","AND(B6>=50000,B7=1)")]):
    r=21+a;first=2+2*a
    sheet.write(f"A{r}",label)
    sheet.write_formula(f"B{r}",f'=IF(AND($B$27="Yes",{legal}),"Yes","—")')
    sheet.write_formula(f"C{r}",f'=IF(B{r}="Yes",$B$11*\'How it settles\'!Q{first}+$B$12*\'How it settles\'!Q{first+1},"")',pct)
    sheet.write_formula(f"D{r}",f'=IF(B{r}="Yes",$B$11*\'How it settles\'!N{first}+$B$12*\'How it settles\'!N{first+1},"")',money)
    sheet.write_formula(f"E{r}",f'=IF(B{r}<>"Yes","",IF(AND(C{r}=MAX(C$21:C$24),COUNTIFS(C$21:C$24,C{r},D$21:D$24,">"&D{r},B$21:B$24,"Yes")=0),"Best",""))')
    for index in range(2):
        line=first+index; base=15+index
        calc.write(f"A{line}",label);calc.write(f"B{line}",("A","B")[index])
        calc.write_formula(f"C{line}",f"={ref}C{11+index}",money)
        calc.write_formula(f"D{line}",f"={ref}B5+({ds})")
        for dest,source in [('E','C'),('F','D')]: calc.write_formula(f"{dest}{line}",f"={ref}{source}5")
        for dest,source in [('G','D'),('H','E'),('I','F')]:
            calc.write_formula(f"{dest}{line}",f"=IF(C{line}>=10000,INT(C{line}*{source}{line}/1000)*100,0)",money)
        calc.write_formula(f"J{line}",f"=C{line}-SUM(G{line}:I{line})",money)
        calc.write_formula(f"K{line}",f"=MAX(D{line}:F{line})")
        calc.write_formula(f"L{line}",f"=COUNTIF(D{line}:F{line},K{line})")
        calc.write_formula(f"M{line}",f"={change}",money)
        # Divide by six only for display; integer sixths retain exact ties.
        for dest,div,shares,seat,net in [('N','G','D','B',f'M{line}'),('O','H','E','C','0'),('P','I','F','D','0')]:
            expr=f"6*({ref}{seat}{base}+{net}+{div}{line})+IF(AND(K{line}>0,{shares}{line}=K{line}),6/L{line}*J{line},0)"
            calc.write_formula(f"{dest}{line}","=("+expr+")/6",money)
        calc.write_formula(f"Q{line}",f"=IF(N{line}=MAX(N{line}:P{line}),1/COUNTIF(N{line}:P{line},N{line}),0)",pct)
calc.freeze_panes(1,2)
bet=book.add_worksheet("My last bet")
bank=book.add_worksheet("Bet lookup")
bet.set_column("A:A",36);bet.set_column("B:B",21);bet.set_column("C:D",16)
bet.merge_range("A1:D1","Which markers win the final duel?",title)
bet.merge_range("A2:D2","Use when you bet last, the two rivals have passed, your cash covers 1,800 kr., and only your wager changes the relative final estates. The field is a fresh level two-year-old duel with fixed move order and no jockey intervention.",note)
bet.set_row(1,55)
names=["Caruso","Figaro","Isolde","Rigoletto","Tristan"]
for cell,label,value in [(4,"First horse to move","Caruso"),(5,"Second horse to move","Figaro"),(6,"Deficit to the richest rival (kr.)",11000),(7,"Rivals tied for richest rival (1/2)",2)]:
    bet.write(f"A{cell}",label);bet.write(f"B{cell}",value,input_num)
for cell in ("B4","B5"):bet.data_validation(cell,dict(validate="list",source=names))
bet.data_validation("B7",dict(validate="list",source=[1,2]))
bet.data_validation("B6",dict(validate="integer",criteria="between",minimum=-1000000000,maximum=1000000000))
bet.merge_range("A9:D9","Enter a negative deficit when you are ahead. Choose 2 when both opponents have the same estate, otherwise choose 1. The table ranks bets by game-winning utility, then expected wealth, then the published physical chip order.",note);bet.set_row(8,55)
rows=list(csv.DictReader((Path(__file__).resolve().parents[1]/'data/neutral-duel-optimal-bets.csv').open()))
bank.write_row("A1",["First","Second","Rivals at top","From (kr.)","Through (kr.)","100 kr.","200 kr.","500 kr.","1000 kr.","Min P","Max P","Index"],header)
bank.set_column("A:L",16)
for j,r in enumerate(rows):
    fields=[r["first"],r["second"],int(r["rivals_tied_at_top"]),int(r["deficit_min_kr"] or -10**9),int(r["deficit_max_kr"] or 10**9)]
    for chip in (100,200,500,1000):
        fields.append({"-1":"Unused","0":r["first"],"1":r["second"]}[r[f"chip_{chip}"]])
    fields += [float(Fraction(r[k])) for k in ("min_win_probability","max_win_probability")]+[j+1]
    bank.write_row(j+1,0,fields)
end=len(rows)+1
def area(col):return f"'Bet lookup'!{col}$2:{col}${end}"
bet.write("A11","Matching row")
bet.write_formula("B11",f'=IF(OR(B4=B5,NOT(ISNUMBER(B6)),INT(B6)<>B6),0,SUMIFS({area("L")},{area("A")},B4,{area("B")},B5,{area("C")},B7,{area("D")},"<="&B6,{area("E")},">="&B6))')
bet.write_row("A13",["Marker","Play it on"],header)
for r,(chip,col) in enumerate(zip((100,200,500,1000),"FGHI"),14):
    bet.write(f"A{r}",chip,money)
    bet.write_formula(f"B{r}",f'=IF(B$11=0,"Check inputs",INDEX({area(col)},B$11))')
for r,(label,col) in enumerate([("Lowest win chance in this interval","J"),("Highest win chance in this interval","K")],20):
    bet.write(f"A{r}",label);bet.write_formula(f"B{r}",f'=IF(B$11=0,"",INDEX({area(col)},B$11))',pct)
bet.merge_range("A23:D23","The same recommended chips are optimal throughout the matching wealth interval. If the two probabilities differ, they give the lowest and highest values in that interval. Other bettors, prizes, horse exposure and Toto receipts can change the optimal bet.",note);bet.set_row(22,58)
bet.freeze_panes(3,0)
sheet.merge_range("A32:E32","For a neutral two-horse final, open the My last bet tab to look up the exact markers.",note)
sheet.set_row(31,30)
bank.freeze_panes(1,2)
book.worksheets_objs[:]=[sheet,bet,calc,bank]
book.close()
