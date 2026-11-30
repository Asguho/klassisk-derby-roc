'use strict';
const $=id=>document.getElementById(id);
function el(tag,text,cls){const n=document.createElement(tag);if(text!==undefined)n.textContent=text;if(cls)n.className=cls;return n;}
const put=(id,text)=>{$(id).textContent=text;};
const fmtInt=new Intl.NumberFormat('en-GB',{maximumFractionDigits:0});
function human(value){return String(value??'').replaceAll('-',' ');}
function integer(v){if(typeof v!=='string'||!/^[-]?\d{1,100}$/.test(v))throw Error('Expected a decimal-string exact numerator or denominator.');return BigInt(v);}
function label(v, fallback){return typeof v==='string'&&v.trim()?v.trim().slice(0,600):fallback;}
function normalize(t, imported=false){
  if(t&&['estimated','estimated-fixed-policy'].includes(t.status))return normalizeSampled(t);
  if(!t||!['exact-conditional','certified-conditional','bounded-conditional'].includes(t.status))throw Error('Import an exact, certified or bounded table from the Roc actions command.');
  if(!Array.isArray(t.actions)||t.actions.length<2||t.actions.length>10000||t.legal_action_count!==t.actions.length)throw Error('Choose a complete Roc action table with at least two legal actions.');
  if(!Number.isInteger(t.seat)||t.seat<0||t.seat>2)throw Error('The table needs an acting seat from 0 to 2.');
  const den=integer(t.win_denominator), wd=integer(t.wealth_denominator);
  if(den<=0n||wd<=0n)throw Error('Both exact denominators must be positive.');
  const seen=new Set();
  const rows=t.actions.map(a=>{
    if(!Number.isSafeInteger(a.id)||seen.has(a.id)||typeof a.label!=='string'||!a.label.trim())throw Error('Every action needs a unique numeric id and a label.');
    seen.add(a.id);
    const lo=integer(a.win_lower_numerator),hi=integer(a.win_upper_numerator);
    if(lo<0n||hi<lo||hi>den)throw Error('A winning-utility interval is outside zero to one.');
    const ml=a.wealth_lower_numerator==null?null:integer(a.wealth_lower_numerator);
    const mh=a.wealth_upper_numerator==null?null:integer(a.wealth_upper_numerator);
    if((ml===null)!==(mh===null)||(ml!==null&&ml>mh))throw Error('Invalid expected-wealth interval.');
    return {id:a.id,name:label(a.label,'Action'),lo,hi,ml,mh};
  });
  const ref=rows.find(a=>a.id===t.reference_id);
  if(!ref)throw Error('The reference action is missing.');
  const recommended=t.recommended_id==null?null:rows.find(a=>a.id===t.recommended_id);
  if(t.recommended_id!=null&&!recommended)throw Error('The recommended action is missing.');
  const p=t.practice??{};
  const c=positionContext(t);
  const phase=human(t.phase)||'Decision';
  return {den,wd,ref,recommended,rows,seat:t.seat,race:t.race,phase,model:human(t.model),scope:human(t.scope),status:human(t.status),
    title:label(p.title,phase[0].toUpperCase()+phase.slice(1)),short:label(p.short,phase[0].toUpperCase()+phase.slice(1)),
    prompt:label(p.prompt,'Which legal action gives your stable the highest chance of winning?'),
    explanation:label(p.explanation,''),source:label(p.source,''),origin:label(p.provenance,imported?'Imported Roc action table':''),
    context:c,imported};
}
function normalizeSampled(t){
  if(!Array.isArray(t.actions)||t.actions.length<2||t.actions.length>10000||(t.legal_action_count!=null&&t.legal_action_count!==t.actions.length)||!Number.isInteger(t.seat)||t.seat<0||t.seat>2)throw Error('Incomplete estimated Roc action table.');
  const maybe=(v,l,h)=>v===null||v===undefined?null:(Number.isFinite(v)&&v>=l&&v<=h?v:NaN);
  function interval(v,l,h){if(!Array.isArray(v)||v.length!==2||!v.every(n=>Number.isFinite(n)&&n>=l-1e-8&&n<=h+1e-8)||v[0]>v[1])throw Error('Invalid estimated interval.');return v;}
  const ids=new Set(),rows=t.actions.map(a=>{
    if(!Number.isSafeInteger(a.id)||ids.has(a.id)||typeof a.label!=='string'||!a.label.trim())throw Error('Invalid estimated action identity.');ids.add(a.id);
    const wp=maybe(a.win_probability,0,1),dp=maybe(a.delta_pp,-100,100),cash=maybe(a.expected_final_wealth_kr,-Infinity,Infinity);
    if([wp,dp,cash].some(Number.isNaN))throw Error('Invalid estimated point value.');
    return {id:a.id,name:label(a.label,'Action'),wp,dp,cash,wi:interval(a.win_interval,0,1),di:interval(a.delta_interval_pp,-100,100),unresolved:a.unresolved_trials??a.unresolved??null};
  });
  const ref=rows.find(a=>a.id===t.reference_id),recommended=rows.find(a=>a.id===t.recommended_id);
  if(!ref)throw Error('Estimated table lacks its reference action.');
  if(t.recommended_id!=null&&!recommended)throw Error('The recommended action is missing.');
  const phase=human(t.phase)||'Estimated decision',title=phase[0].toUpperCase()+phase.slice(1);
  const info=t.practice||{},context=positionContext(t);
  if(t.samples_per_action!=null||t.paired_trials_per_action!=null)context.samples_per_action=t.samples_per_action??t.paired_trials_per_action;
  if(Array.isArray(t.policies??t.continuation_policies))context.continuation_policies=t.policies??t.continuation_policies;
  if(Number.isFinite(t.simultaneous_confidence??t.confidence))context.simultaneous_confidence=t.simultaneous_confidence??t.confidence;
  if(t.seed!=null||t.analysis_seed!=null)context.base_seed=t.seed??t.analysis_seed;
  if(t.interval_method)context.interval_method=label(t.interval_method,'');
  if(t.actions.find(a=>a.id===ref.id)?.after_plan)context.reference_holdings=t.actions.find(a=>a.id===ref.id).after_plan;
  return {rows,ref,recommended,sampled:true,basis:t.selection_status??t.recommendation_basis,seat:t.seat,race:t.race,phase,model:label(t.objective,'Fixed continuation policies'),status:'estimated',scope:phase,title:label(info.title,title),short:label(info.short,title),prompt:label(info.prompt,'Which action would you take against the stated continuation policies?'),explanation:label(info.explanation,'The intervals include sampling uncertainty and unresolved paths. Paired changes use the same trial seeds for both actions.'),origin:label(info.provenance,'Imported estimated Roc action table'),source:label(info.source,''),context};
}
function sampleNum(n){return new Intl.NumberFormat('en-GB',{minimumFractionDigits:2,maximumFractionDigits:2}).format(n).replace('-','−');}
function sampledPct(n){return sampleNum(n*100)+'%';}
function sampledDelta(n){return (n>0?'+':'')+sampleNum(n)+' pp';}
function sampledDisplay(point,limits,fmt){const v=fmt(limits[0])+' to '+fmt(limits[1]);return point==null?v:fmt(point)+' ('+v+')';}
// Grade and format using the exact integers; round decimal percentages only for display.
function decimalRatio(n,d,places){const p=10n**BigInt(places),abs=n<0n?-n:n,val=(abs*p*2n+d)/(2n*d);
 const whole=val/p,tail=places?'.'+String(val%p).padStart(places,'0'):'';
 return (n<0n&&val!==0n?'−':'')+fmtInt.format(whole)+tail;}
function fraction(n,d){let a=n<0n?-n:n,b=d;while(b){[a,b]=[b,a%b];}return String(n/a)+(d/a===1n?'':'/'+String(d/a));}
function pct(n,d){return decimalRatio(100n*n,d,2)+'%';}
function delta(n,d){return (n>0n?'+':'')+decimalRatio(n*100n,d,2)+' pp';}
function range(lo,hi,fmt){return lo===hi?fmt(lo):fmt(lo)+' to '+fmt(hi);}
function deltas(row,game){return row===game.ref?[0n,0n]:[row.lo-game.ref.hi,row.hi-game.ref.lo];}
function winText(row,game){if(game.sampled)return sampledDisplay(row.wp,row.wi,sampledPct);return range(row.lo,row.hi,n=>pct(n,game.den));}
function change(row,game){if(game.sampled)return sampledDisplay(row.dp,row.di,sampledDelta);const [a,b]=deltas(row,game);return range(a,b,n=>delta(n,game.den));}
function money(row,g){if(g.sampled)return row.cash===null?'Unavailable':sampleNum(row.cash)+' kr.';return row.ml===null?'Unavailable':range(row.ml,row.mh,n=>decimalRatio(n,g.wd,2)+' kr.');}
function judgment(a,g){
 if(g.sampled){
   if(['empirical-ranking','empirical_only'].includes(g.basis))return ['The estimate is inconclusive',
     (g.recommended?g.recommended.name+' leads in this sample. ':'')+'The simulations leave room for another move to be better.'];
   if(!g.recommended)return ['No recommendation yet','The sample leaves the best move unresolved.'];
   return a===g.recommended?['Matches the sampled recommendation','The ranking assumes the continuation policies shown for this position.']:['Estimated action comparison','The sampled recommendation is '+g.recommended.name+'.'];
 }
 const exact=g.rows.every(r=>r.lo===r.hi);
 if(exact){
   const max=g.rows.reduce((m,r)=>r.lo>m?r.lo:m,0n),best=g.rows.filter(r=>r.lo===max);
   if(a.lo<max)return ['A higher win chance was available',best[0].name+' improves your winning utility by '+delta(max-a.lo,g.den)+'.'];
   if(best.length===1)return ['Highest win chance','Your action is the unique maximizer of winning probability.'];
   if(best.every(r=>r.ml!==null&&r.ml===r.mh)){
     const peak=best.reduce((m,r)=>r.ml>m?r.ml:m,best[0].ml),winners=best.filter(r=>r.ml===peak);
     if(a.ml<peak)return ['Tied on win chance','The wealth tie-break favors '+winners[0].name+' by '+decimalRatio(peak-a.ml,g.wd,2)+' kr. in expected final wealth.'];
     if(winners.length!==best.length)return ['Wins the wealth tie-break','Several actions give the same highest winning probability. Your choice also maximizes expected final wealth among them.'];
     return ['Equally optimal','These actions tie on winning probability and expected final wealth.'];
   }
   if(g.recommended && best.includes(g.recommended) && g.recommended.ml !== null){
     const winner=g.recommended;
     if(best.every(r=>r===winner || (r.mh!==null && winner.ml>=r.mh))){
       if(a===winner)return ['Wins the wealth tie-break','This action also maximizes expected final wealth among the actions tied on winning probability.'];
       if(a.mh!==null && winner.ml>a.mh)return ['Tied on win chance','The wealth bounds favor '+winner.name+' among the actions tied on winning probability.'];
     }
   }
   return ['Tied on win chance','Your choice maximizes winning probability. The wealth bounds leave the secondary ranking unresolved.'];
 }
 const superior=g.rows.find(r=>r.lo>a.hi);
 if(superior)return ['A better action is certified',superior.name+' has a higher winning probability even at its lower bound.'];
 if(g.recommended===a)return ['Certified recommendation','The Roc table certifies this action using the stated bounds and tie-break.'];
 return ['The bounds overlap','This table does not establish the exact difference between these actions.'];
}
const games=JSON.parse($('cases').textContent).map(t=>normalize(t));
let position=0,choice=null,revealed=false,history=[];
const storeKey='derby-practice-history-v1';
try{const prev=JSON.parse(sessionStorage.getItem(storeKey)||'[]');if(Array.isArray(prev))history=prev.slice(-2000).filter(x=>x&&typeof x.title==='string'&&typeof x.action==='string');}catch{}
const builtinCount = games.length;
const importsKey = 'derby-practice-imports-v2';
const sessionKey = 'derby-practice-screen-v2';
let importedTables = [];

function readSession(key, fallback) {
  try {
    const saved = sessionStorage.getItem(key);
    return saved ? JSON.parse(saved) : fallback;
  } catch { return fallback; }
}
function saveScreen() {
  const game = games[position];
  if (!game) return;
  const screen = {
    source: position < builtinCount ? game.source : null,
    imported: position < builtinCount ? null : position - builtinCount,
    title: game.title,
    choice: choice?.id ?? null,
    revealed,
    historyOpen: !$('history-view').hidden
  };
  try { sessionStorage.setItem(sessionKey, JSON.stringify(screen)); } catch {}
}
function restoreScreen() {
  const saved = readSession(sessionKey, {});
  const tables = readSession(importsKey, []);
  if (Array.isArray(tables)) {
    try {
      const normalized = tables.map(table => normalize(table, true));
      games.push(...normalized);
      importedTables = tables;
    } catch { /* Ignore stale tables from an older version. */ }
  }
  const importedIndex = saved && Number.isInteger(saved.imported) ? builtinCount + saved.imported : -1;
  const index = importedIndex >= builtinCount ? importedIndex : games.slice(0,builtinCount).findIndex(g => g.source === saved?.source);
  const valid = index >= 0 && games[index]?.title === saved?.title;
  loadPosition(valid ? index : 0, false, valid ? saved.choice : null);
  if (valid && saved.revealed && choice) showResult(false);
  if (saved?.historyOpen) view('history');
}
function status(msg,error=false){$('notice').hidden=!msg;put('notice',msg);$('notice').className=error?'note error':'note';}
function view(which){const h=which==='history';$('practice-view').hidden=h;$('history-view').hidden=!h;
 for(const [id,on] of [['practice-tab',!h],['history-tab',h]]){if(on)$(id).setAttribute('aria-current','page');else $(id).removeAttribute('aria-current');}
 if(h){showHistory();$('hist-title').focus({preventScroll:true});} saveScreen();}
function menus(){
 const list=$('case-list'),select=$('selector');list.replaceChildren();select.replaceChildren();
 games.forEach((g,i)=>{const b=el('button');b.type='button';b.append(el('span',String(i+1).padStart(2,'0'),'case-marker'),el('span',g.short));if(i===position)b.setAttribute('aria-current','true');b.onclick=()=>loadPosition(i,true);list.append(b);
 const o=el('option',String(i+1)+'. '+g.short);o.value=String(i);select.append(o);});select.value=String(position);
}
function positionContext(table){
 const asRecord=value=>value&&typeof value==='object'&&!Array.isArray(value)?value:{};
 const context={...asRecord(table.state),...asRecord(table.practice?.context)};
 if(context.toto==null&&Number.isFinite(context.pot))context.toto=context.pot;
 if(context.round==null&&Number.isInteger(context.race_state?.round))context.round=context.race_state.round;
 return context;
}
const horseCards=new Map(JSON.parse($('horse-programmes').textContent).map(h=>[h.name,h]));
function stateFact(list,name,value){if(value==null||value==='')return;list.append(el('dt',name),el('dd',value));}
function shortHoldings(lots){
 const quantities=new Map();
 for(const lot of lots){if(typeof lot!=='string')continue;const name=lot.replace(/ \(slot \d+\)$/,'');quantities.set(name,(quantities.get(name)||0)+1);}
 return [...quantities].map(([name,count])=>count===1?name:name+' × '+count).join(', ');
}
function showState(g){
 const c=g.context,track=c.race_state??{},p=$('pot'),a=$('accounts'),bar=$('runners'),facts=$('state-facts'),details=$('state-details');
 for(const node of [p,a,bar,facts,details])node.replaceChildren();
 const rows=Array.isArray(c.seats)?c.seats:[],positions=Array.isArray(c.positions)?c.positions:[];
 const pool=new Map((Array.isArray(c.horses)?c.horses:[]).filter(h=>typeof h?.name==='string').map(h=>[h.name,h]));
 const num=value=>Number.isFinite(value)?fmtInt.format(value):null;
 if(num(c.toto)!==null)p.append('Toto balance  ',el('b',num(c.toto)+' kr.'));
 if(rows.length===3&&rows.every(s=>s&&['cash','debt','shares'].every(k=>Number.isFinite(s[k])))){
  const table=el('table'),head=table.createTHead().insertRow();
  for(const name of ['Stable','Cash (kr.)','Debt (kr.)','Toto shares']){const h=el('th',name);h.scope='col';head.append(h);}
  const body=table.createTBody();
  rows.forEach((s,i)=>{
   const id=Number.isInteger(s.seat)?s.seat:i,tr=body.insertRow(),cell=el('th','Seat '+id);cell.scope='row';
   if(id===g.seat){tr.className='actor';cell.append(el('span','You','you'));}
   tr.append(cell);for(const k of ['cash','debt','shares'])tr.append(el('td',num(s[k])));
   const assets=Array.isArray(s.holdings)?shortHoldings(s.holdings)||'No holdings':Object.entries(c.horse_owners??{}).filter(([,owner])=>owner===id).map(([horse])=>horse).join(', ');
   const subtitle=[assets,s.insured===true?'Insured':'',s.eliminated===true?'Eliminated':''].filter(Boolean).join(' · ');
   if(subtitle){const extra=body.insertRow();extra.className='state-holdings';const td=extra.insertCell();td.colSpan=4;td.textContent=subtitle;}
  });
  a.append(table);
 }else a.append(el('p','Seat '+g.seat+' acts. Individual account balances are unavailable.','unknown'));
 const colors=new Map([['White','#f9f6e9'],['Black','#32322e'],['Red','#a84632'],['Blue','#3b6388'],['Yellow','#d7aa3e']]);
 const entries=new Map();
 if(Array.isArray(c.entries)&&Array.isArray(c.seat_order))c.entries.forEach((names,i)=>{if(Array.isArray(names))for(const name of names)entries.set(name,c.seat_order[i]);});
 for(const r of positions.slice(0,6)){
  if(typeof r?.horse!=='string')continue;
  const owned=pool.get(r.horse),card=horseCards.get(r.horse),age=owned?.age??card?.age,color=r.color??owned?.color??card?.color;
  const ownerValue=owned?.owner??c.horse_owners?.[r.horse],owner=typeof ownerValue==='string'?/^Player\(([0-2])\)$/.exec(ownerValue)?.[1]:ownerValue;
  const pieces=[];
  if(color)pieces.push(color);
  if(owner!=null)pieces.push('seat '+owner);
  else if(ownerValue==='Bank')pieces.push('bank-owned');
  else if(Number.isInteger(entries.get(r.horse)))pieces.push('entered by seat '+entries.get(r.horse));
  const goal={2:32,3:36,4:40,5:44}[age];
  if(Number.isInteger(r.field))pieces.push('field '+r.field+(goal?' of '+goal:''));
  if(r.status&&r.status!=='Running')pieces.push(String(r.status));
  if(r.star===true)pieces.push('star jockey');
  if(r.skip===true)pieces.push('skips next move');
  if(r.steady===true)pieces.push('steady speed');
  if(typeof r.waiting==='string'&&r.waiting!=='Free')pieces.push('waiting ('+r.waiting+')');
  if(r.status==='Running'&&Number.isInteger(c.round)&&c.round>0&&Array.isArray(card?.movement)&&card.movement.length===12&&card.age===age)pieces.push('printed move '+card.movement[(c.round-1)%12]+' this round');
  const row=el('p',undefined,'state-runner'),dot=el('i',undefined,'silk');dot.setAttribute('aria-hidden','true');dot.style.backgroundColor=colors.get(color)||'#759183';
  row.append(dot,el('strong',r.horse),document.createTextNode(pieces.length?' · '+pieces.join(' · '):''));bar.append(row);
 }
 const order=Array.isArray(c.seat_order)?c.seat_order:[];
 if(order.length)stateFact(facts,'Stable order',order.map(seat=>'Seat '+seat).join(' → '));
 if(!positions.length&&Array.isArray(c.entries)&&Array.isArray(c.seat_order)){
  const registrations=c.entries.map((names,i)=>Array.isArray(names)&&i<c.seat_order.length?'Seat '+c.seat_order[i]+' · '+(names.join(', ')||'passed'):null).filter(Boolean);
  stateFact(facts,'Entries',registrations.join(' / ')||'No entries announced');
 }
 if(!positions.length&&num(c.entry_fee_kr)!==null)stateFact(facts,'Entry fee',num(c.entry_fee_kr)+' kr. per horse');
 if(Array.isArray(c.toto_colors)&&c.toto_colors.length)stateFact(facts,'Toto bets',c.toto_colors.join(' and ')+(num(c.scheduled_stake_per_color_kr)!==null?' · '+num(c.scheduled_stake_per_color_kr)+' kr. per color':''));
 const bets=c.bets??c.personal_bets;
 if(Array.isArray(bets)){
  const label=b=>typeof b==='string'?b:(b&&Number.isInteger(b.seat)&&typeof b.color==='string'&&num(b.kr??b.amount)!==null?'Seat '+b.seat+' · '+b.color+' '+num(b.kr??b.amount)+' kr.':null);
  const known=bets.map(label).filter(Boolean);
  stateFact(facts,'Personal bets',!bets.length?'None placed':known.length===bets.length?known.join(' / '):bets.length+' recorded');
 }
 if(Array.isArray(c.remaining_managers)&&c.remaining_managers.every(Number.isInteger))stateFact(facts,'Managers remaining',c.remaining_managers.map(id=>'Seat '+id).join(', ')||'None');
 if(Array.isArray(c.used_management_actions)&&c.used_management_actions.length)stateFact(facts,'Already used',c.used_management_actions.map(human).join(', '));
 if(typeof c.bank_inventory==='string')stateFact(facts,'Bank inventory',c.bank_inventory);
 if(Array.isArray(c.marker_cash_kr)&&c.marker_cash_kr.length===3&&c.marker_cash_kr.every(Number.isFinite))
  stateFact(facts,'Betting limits',c.marker_cash_kr.map((v,i)=>'Seat '+i+' · '+num(v)+' kr.').join(' / '));
 if(Array.isArray(c.outcomes))for(const outcome of c.outcomes){
  if(!outcome||typeof outcome.color!=='string')continue;
  const probability=Number.isFinite(outcome.probability)&&outcome.probability>=0&&outcome.probability<=1?new Intl.NumberFormat('en-GB',{style:'percent',maximumFractionDigits:3}).format(outcome.probability):typeof outcome.probability==='string'?outcome.probability:null;
  const prices=[probability&&probability+' chance',Number.isFinite(outcome.gross_multiplier)?outcome.gross_multiplier+'× gross payout':null];
  if(Array.isArray(outcome.wealth_before_bets_kr)&&outcome.wealth_before_bets_kr.length===3&&outcome.wealth_before_bets_kr.every(Number.isFinite))prices.push('wealth before bets '+outcome.wealth_before_bets_kr.map((v,i)=>'seat '+i+' '+num(v)+' kr.').join(', '));
  stateFact(facts,outcome.color+' wins',prices.filter(Boolean).join(' · '));
 }
 const pending=c.event??c.pending;
 if(typeof pending==='string'){
  const card=/^SelectRed\((\d+)\)$/.exec(pending),who=/^ChooseOrder\((\d+)\)$/.exec(pending);
  if(card)stateFact(facts,'Decision','Chance card '+card[1]);
  else if(who)stateFact(facts,'Decision','Seat '+who[1]+' chooses the horse order');
  else if(!['entry','management','bet','insurance','jockey','Idle','Turn'].includes(pending))stateFact(facts,'Decision',pending);
 }
 const addGroup=(name,lines)=>{if(!lines.children.length)return;details.append(el('h4',name,'state-extra-title'),lines);};
 const more=el('dl',undefined,'state-extra-facts');
 const cursor=track.current_slot??c.cursor;if(Number.isInteger(cursor)&&typeof positions[cursor]?.horse==='string')stateFact(more,'Current slot',positions[cursor].horse);
 if(rows.length&&rows.every(s=>typeof s?.insured==='boolean'))stateFact(more,'Insurance',rows.map((s,i)=>s.insured?'Seat '+(s.seat??i):null).filter(Boolean).join(', ')||'No insured stables');
 if(typeof track.held_effects==='string'&&track.held_effects!=='[]')stateFact(more,'Ongoing effects',track.held_effects);
 for(const r of positions){if(typeof r?.horse==='string'&&Number.isFinite(r.last_move))stateFact(more,r.horse+' last move',num(r.last_move)+' fields');}
 addGroup('Race details',more);
 if(pool.size){
  const list=el('dl',undefined,'state-extra-facts');
  for(const h of pool.values()){
   const owner=typeof h.owner==='string'?/^Player\(([0-2])\)$/.exec(h.owner)?.[1]:null;
   const lines=[h.color,Number.isInteger(h.age)?'age '+h.age:null,owner!=null?'seat '+owner:h.owner==='Bank'?'bank-owned':null,Number.isInteger(h.wins)?h.wins+(h.wins===1?' win':' wins'):null,num(h.value_kr)!==null?num(h.value_kr)+' kr.':null,h.sick===true?'sick':null].filter(Boolean);
   stateFact(list,h.name,lines.join(' · '));
  }
  const panel=el('details',undefined,'state-source');panel.append(el('summary','Horse register ('+pool.size+')'),list);details.append(panel);
 }

 for(const [name,deck,prefix] of [['Galop',track.galop,'blue'],['Chance',track.chance??c.chance_deck,'red']]){
  const unknown=deck?.unseen_cards??c[prefix+'_unknown'],bottom=deck?.known_bottom??c[prefix+'_bottom'],held=deck?.held??c[prefix+'_held'];
  const list=el('dl',undefined,'state-extra-facts');
  if(Array.isArray(unknown)){
   const counts=new Map();for(const id of unknown){if(Number.isInteger(id))counts.set(id,(counts.get(id)||0)+1);}
   stateFact(list,'Unseen effects',unknown.length?unknown.length+' cards · '+[...counts].map(([id,n])=>n===1?String(id):id+' × '+n).join(', '):'None');
  }
  if(Array.isArray(bottom))stateFact(list,'Known bottom order',bottom.join(' → ')||'Empty');
  if(Array.isArray(held))stateFact(list,'Held card IDs',held.join(', ')||'None');
  addGroup(name+' deck',list);
 }
 put('context',[g.origin,g.source,'Model: '+g.model,...(Object.keys(c).length?['',JSON.stringify(c,null,2)]:[])].filter(Boolean).join('\n'));
 $('detail').open=false;$('context').parentElement.open=false;
}
const pageSize = 12;
let resultPage = 0;

function actionMatches(row, query) {
  const text = (row.id + ' ' + row.name).toLocaleLowerCase();
  return query.trim().toLocaleLowerCase().split(/\s+/u).every(word => text.includes(word));
}

function makeChoices(game, restoredId) {
  const options = $('options');
  options.replaceChildren();
  const restored = game.rows.find(row => row.id === restoredId) || null;
  setChoice(restored);
  if (game.rows.length <= pageSize) {
    for (const row of game.rows) {
      const item = el('label', undefined, 'option');
      const radio = el('input');
      radio.type = 'radio';
      radio.name = 'decision';
      radio.value = String(row.id);
      radio.checked = row === restored;
      radio.onchange = () => setChoice(row);
      item.append(radio, el('span', row.name));
      options.append(item);
    }
    return;
  }
  const group = el('div', undefined, 'large-choices');
  const queryLabel = el('label', 'Find a legal move');
  const query = el('input');
  query.type = 'search';
  query.placeholder = 'Horse, color or action';
  query.id = 'move-filter';
  queryLabel.htmlFor = query.id;
  const list = el('select');
  list.setAttribute('aria-label', 'Select a legal action');
  const count = el('output');
  count.setAttribute('aria-live', 'polite');
  function update() {
    const matches = game.rows.filter(row => actionMatches(row, query.value));
    const placeholder = el('option', matches.length ? 'Choose a move' : 'No matching moves');
    placeholder.value = '';
    list.replaceChildren(placeholder);
    for (const row of matches) {
      const option = el('option', row.name);
      option.value = String(row.id);
      list.append(option);
    }
    if (choice && matches.includes(choice)) list.value = String(choice.id);
    else if (choice) setChoice(null);
    list.disabled = !matches.length;
    count.textContent = matches.length + ' of ' + game.rows.length + ' moves';
  }
  list.onchange = () => setChoice(game.rows.find(row => String(row.id) === list.value) || null);
  query.oninput = update;
  group.append(queryLabel, query, list, count);
  options.append(group);
  update();
}

function rankedValue(row, game, order) {
  if (game.sampled) return order === 'wealth' ? row.cash : row.wp;
  return order === 'wealth' ? row.ml : row.lo;
}

function renderComparison() {
  const game = games[position];
  const large = game.rows.length > pageSize;
  const query = large ? $('results-filter').value : '';
  const order = large ? $('results-order').value : 'legal';
  const rows = game.rows.filter(row => actionMatches(row, query));
  if (order !== 'legal') rows.sort((a, b) => {
    const x = rankedValue(a, game, order), y = rankedValue(b, game, order);
    if (x === y) return 0;
    if (x === null) return 1;
    if (y === null) return -1;
    return x > y ? -1 : 1;
  });
  const start = resultPage * pageSize;
  const shown = rows.slice(start, start + pageSize);
  const body = $('comparison');
  body.replaceChildren();
  for (const row of shown) {
    const tr = el('tr'), name = el('td', row.name), tags = [];
    if (row === choice) { tags.push('Your choice'); tr.classList.add('picked'); }
    if (row === game.ref) tags.push('Reference');
    if (row === game.recommended) tags.push(game.sampled ? 'Sample recommendation' : 'Recommended');
    if (tags.length) name.append(el('small', tags.join(' · ')));
    tr.append(name);
    for (const [caption, value] of [['Win chance',winText(row,game)], ['Δ vs reference',change(row,game)], ['Expected wealth',money(row,game)]]) {
      const cell = el('td', value);
      cell.dataset.caption = caption;
      tr.append(cell);
    }
    body.append(tr);
  }
  $('compare-tools').hidden = !large;
  $('compare-pages').hidden = !large;
  put('range-label', rows.length ? (start+1)+'–'+(start+shown.length)+' of '+rows.length+' moves' : 'No matching moves. Clear the search to see all actions.');
  $('prev-page').disabled = resultPage === 0;
  $('next-page').disabled = start + shown.length >= rows.length;
}

function resetComparison(game) {
  const controls = $('next').parentElement;
  if (game.rows.length > pageSize) $('compare-tools').before(controls);
  else $('result').append(controls);
  resultPage = 0;
  $('results-filter').value = '';
  $('results-order').value = 'legal';
  const hasBounds = !game.sampled && game.rows.some(r => r.lo !== r.hi);
  const wealthBounds = !game.sampled && game.rows.some(r => r.ml !== r.mh);
  $('results-order').options[1].textContent = hasBounds ? 'Highest lower win bound' : game.sampled ? 'Highest estimated win chance' : 'Highest win chance';
  $('results-order').options[2].textContent = wealthBounds ? 'Highest lower wealth bound' : 'Highest expected wealth';
  renderComparison();
}
for (const [id, event] of [['results-filter','input'],['results-order','change']]) {
  $(id).addEventListener(event, () => { resultPage = 0; renderComparison(); });
}
$('prev-page').onclick = () => { resultPage--; renderComparison(); };
$('next-page').onclick = () => { resultPage++; renderComparison(); };
function setChoice(a){choice=a;$('check').disabled=!choice;saveScreen();}
function loadPosition(i,focus=false,restoredId=null){position=i;choice=null;revealed=false;view('practice');menus();status('');const g=games[i];
 const meta=$('byline');meta.replaceChildren();const parts=[g.sampled?'Estimated':g.status==='exact conditional'?'Exact':g.status==='certified conditional'?'Certified':'Bounded',g.race!=null?'Race '+g.race:null,Number.isInteger(g.context.round)?'Round '+g.context.round:null,'Seat '+g.seat].filter(Boolean);
 parts.forEach((p,k)=>{if(k)meta.append(el('i','', 'sep'));meta.append(el('span',p));});put('title',g.title);put('intro',g.prompt);showState(g);
 makeChoices(g, restoredId);
 $('form').hidden=false;$('result').hidden=true;$('exact').open=false;if(focus){$('title').focus();}}
function showResult(recordAttempt=true){if(!choice||revealed)return;revealed=true;const g=games[position],a=choice;const [headline,description]=judgment(a,g);
 put('result-title',headline);put('verdict','You chose '+a.name+'. '+description);
 const metrics=$('metrics');
 metrics.replaceChildren();
 const summary = g.sampled ? [
   [a.wp === null ? 'Unresolved' : sampledPct(a.wp), 'Estimated game win chance', a.wi, sampledPct],
   [a.dp === null ? 'Unresolved' : sampledDelta(a.dp), 'Change vs reference', a.di, sampledDelta]
 ] : [[winText(a,g), 'Your game win chance'], [change(a,g), 'Change vs reference']];
 for(const [value,caption,band,format] of summary){
   const block=el('div',undefined,'metric');
   block.append(el('strong',value),el('span',caption));
   if(band && band[0]!==band[1]){
     const confidence=g.context.simultaneous_confidence;
     const interval=Number.isFinite(confidence)?Math.round(100*confidence)+'% interval':'Interval';
     block.append(el('small',interval+' · '+format(band[0])+' to '+format(band[1])));
   }
   metrics.append(block);
 }
 resetComparison(g);
 put('next',position===games.length-1?'Review practice history':'Next position →');
 put('explanation',g.explanation);$('explanation').hidden=!g.explanation;put('objective',(g.sampled?'Parentheses show the simultaneous '+(Number.isFinite(g.context.simultaneous_confidence)?Math.round(g.context.simultaneous_confidence*100)+'% ':'')+'uncertainty intervals. ':'')+'Winning utility includes your share of a tied first place. Equal win chances are ranked by expected final wealth. Reference action: '+g.ref.name+'.');
 if(g.sampled){$('exact').querySelector('summary').textContent='Sampling details and reference';put('fractions',[g.origin,'Reference: '+g.ref.name,'Trials per action: '+String(g.context.samples_per_action??'unspecified'),g.context.interval_method||'', 'Unresolved trials for your action: '+String(a.unresolved??'unspecified')].join('\n'));}else{$('exact').querySelector('summary').textContent='Exact values and reference';put('fractions',[g.origin,g.status+' · '+g.model,'Reference: '+g.ref.name,...g.rows.map(r=>r.name+'\n  Win: '+range(r.lo,r.hi,n=>fraction(n,g.den))+'\n  Change: '+range(...deltas(r,g),n=>fraction(n*100n,g.den)+' pp')+'\n  Expected wealth: '+(r.ml===null?'unavailable':range(r.ml,r.mh,n=>fraction(n,g.wd)+' kr.')))].filter(Boolean).join('\n'));}
 const record={time:new Date().toISOString(),title:g.title,seat:String(g.seat),action:a.name,reference:g.ref.name,win:winText(a,g),delta:change(a,g),wealth:money(a,g),result:headline,status:g.status,win_exact:g.sampled?'':range(a.lo,a.hi,n=>fraction(n,g.den)),delta_exact_pp:g.sampled?'':range(...deltas(a,g),n=>fraction(100n*n,g.den))};
 if(recordAttempt){history.push(record);history=history.slice(-2000);try{sessionStorage.setItem(storeKey,JSON.stringify(history));}catch{}}
 $('form').hidden=true;$('result').hidden=false;if(recordAttempt)$('result-title').focus();saveScreen();}
function showHistory(){const h=$('history-rows');h.replaceChildren();$('export').disabled=!history.length;put('history-count',history.length?history.length+' recorded decision'+(history.length===1?'':'s')+' in this tab.':'Your checked decisions will appear here.');
 if(!history.length)return;const t=el('table',undefined,'compare'),head=t.createTHead().insertRow();for(const x of ['Position','Your action','Win chance','Δ vs reference','Outcome']){const th=el('th',x);th.scope='col';head.append(th);}const body=t.createTBody();for(const r of history.slice().reverse()){const tr=body.insertRow();for(const k of ['title','action','win','delta','result'])tr.append(el('td',String(r[k]??'')));}h.append(t);}
function downloadCsv(keys,rows,name,numericColumns=[]){
 const numeric=new Set(numericColumns);
 function cell(value,key){
  if(typeof value==='bigint'||(typeof value==='number'&&Number.isFinite(value)))return String(value);
  let text=String(value??'');
  if(numeric.has(key)&&/^-?\d+(?:\.\d+)?$/.test(text))return text;
  if(/^[\s]*[=+@-]/.test(text))text="'"+text;
  return '"'+text.replaceAll('"','""')+'"';
 }
 const lines=[keys.map(k=>cell(k)).join(','),...rows.map(r=>keys.map(k=>cell(r[k],k)).join(','))];
 const u=URL.createObjectURL(new Blob(['\ufeff',lines.join('\r\n')],{type:'text/csv;charset=utf-8'})),a=el('a');a.href=u;a.download=name;a.click();setTimeout(()=>URL.revokeObjectURL(u),800);
}
function exportCsv(){if(history.length)downloadCsv(['time','title','seat','action','reference','win','delta','wealth','result','status','win_exact','delta_exact_pp'],history,'derby-practice-history.csv');}
function exportTable(){
 if(!revealed)return;
 const g=games[position];
 const numeric=['win_probability','win_lower','win_upper','delta_pp','delta_lower_pp','delta_upper_pp','expected_final_wealth_kr','wealth_lower_kr','wealth_upper_kr'];
 // Keep exact integer pairs as well as spreadsheet decimals. Round interval endpoints outwards.
 function decimal(n,d,side){
  if(n==null)return null;
  const places=String(d).length+17,scale=10n**BigInt(places),scaled=n*scale;
  let q=scaled/d;
  const r=scaled%d;
  if(side==='lo'&&r<0n)q--;
  else if(side==='hi'&&r>0n)q++;
  else if(side==='point'&&2n*(r<0n?-r:r)>=d)q+=r<0n?-1n:1n;
  const abs=q<0n?-q:q,tail=String(abs%scale).padStart(places,'0').replace(/0+$/,'');
  return (q<0n?'-':'')+String(abs/scale)+(tail?'.'+tail:'');
 }
 const rows=g.rows.map(r=>{
  const [dl,du]=g.sampled?[null,null]:deltas(r,g);
  return {id:r.id,action:r.name,seat:g.seat,status:g.status,reference:r===g.ref?'yes':'',win_chance:winText(r,g),delta_vs_reference_pp:change(r,g),expected_wealth_kr:money(r,g),win_exact:g.sampled?'':range(r.lo,r.hi,n=>fraction(n,g.den)),delta_exact_pp:g.sampled?'':range(dl,du,n=>fraction(n*100n,g.den)),
   win_probability:g.sampled?r.wp:r.lo===r.hi?decimal(r.lo,g.den,'point'):null,
   win_lower:g.sampled?r.wi[0]:decimal(r.lo,g.den,'lo'),win_upper:g.sampled?r.wi[1]:decimal(r.hi,g.den,'hi'),
   delta_pp:g.sampled?r.dp:dl===du?decimal(dl*100n,g.den,'point'):null,
   delta_lower_pp:g.sampled?r.di[0]:decimal(dl*100n,g.den,'lo'),delta_upper_pp:g.sampled?r.di[1]:decimal(du*100n,g.den,'hi'),
   expected_final_wealth_kr:g.sampled?r.cash:r.ml===r.mh?decimal(r.ml,g.wd,'point'):null,
   wealth_lower_kr:g.sampled?null:decimal(r.ml,g.wd,'lo'),wealth_upper_kr:g.sampled?null:decimal(r.mh,g.wd,'hi'),
   win_denominator:g.den,win_lower_numerator:r.lo,win_upper_numerator:r.hi,delta_lower_numerator:dl,delta_upper_numerator:du,
   wealth_denominator:g.wd,wealth_lower_numerator:r.ml,wealth_upper_numerator:r.mh,
   title:g.title,race:g.race,phase:g.phase,model:g.model,scope:g.scope,source:g.source,provenance:g.origin,
   reference_id:g.ref.id,recommended_id:g.recommended?.id,legal_action_count:g.rows.length,
   samples_per_action:g.context.samples_per_action,analysis_seed:g.context.base_seed,
   continuation_policies:Array.isArray(g.context.continuation_policies)?JSON.stringify(g.context.continuation_policies):null,
   simultaneous_confidence:g.context.simultaneous_confidence,interval_method:g.context.interval_method,unresolved_trials:r.unresolved};
 });
 downloadCsv(Object.keys(rows[0]),rows,'derby-action-table.csv',numeric);
}
$('table-export').onclick=exportTable;
$('form').onsubmit=e=>{e.preventDefault();showResult();};$('next').onclick=()=>{if(position+1<games.length)loadPosition(position+1,true);else view('history');};$('again').onclick=()=>loadPosition(position,true);$('selector').onchange=e=>loadPosition(Number(e.target.value),true);
$('history-tab').onclick=()=>view('history');$('practice-tab').onclick=()=>view('practice');$('export').onclick=exportCsv;$('import').onclick=()=>$('file').click();
$('file').onchange=async e=>{const f=e.target.files[0];e.target.value='';if(!f)return;
 try{if(f.size>5_000_000)throw Error('Choose a JSON file smaller than 5 MB.');const data=JSON.parse(await f.text()),arr=Array.isArray(data)?data:[data];if(!arr.length||arr.length>50)throw Error('Import between 1 and 50 tables at once.');const more=arr.map(t=>normalize(t,true)),idx=games.length;games.push(...more);importedTables.push(...arr);
 let retained=true;try{sessionStorage.setItem(importsKey,JSON.stringify(importedTables));}catch{retained=false;}
 loadPosition(idx,true);status('Imported '+more.length+' position'+(more.length===1?'':'s')+'.'+(retained?'':' Browser storage is full or unavailable. Reimport this file after a refresh.'));}catch(err){status('Import failed. '+String(err.message||err).slice(0,250),true);}};
restoreScreen();
document.documentElement.classList.add('trainer-ready');
