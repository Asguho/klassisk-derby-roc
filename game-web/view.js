/* Presentation of the public Roc menu. Only IDs supplied by the engine can be played. */
(() => {
'use strict';
const $=id=>document.getElementById(id);
const node=(tag,text,cls)=>{const el=document.createElement(tag);if(text!=null)el.textContent=text;if(cls)el.className=cls;return el;};
const money=n=>Number.isFinite(n)?new Intl.NumberFormat('en-GB',{maximumFractionDigits:2}).format(n)+' kr.':'Unavailable';
const digits=n=>new Intl.NumberFormat('en-GB').format(n);
const title=s=>String(s??'').replace(/^./,letter=>letter.toUpperCase());
const show=(id,visible)=>{$(id).hidden=!visible;};
const action=(name,cb,cls='quiet-button')=>{const b=node('button',name,cls);b.type='button';b.onclick=cb;return b;};
const call=(method,...args)=>window.DerbyGame?.[method]?.(...args);
const names=['','The opening race','Forårsløb','The first maiden race','Three-year-olds and up','The second maiden race','Derby Trial Stakes','The handicap race','Grand Prix','The last maiden race','The Derby'];
const colors={White:'#f5f2dd',Yellow:'#e1b445',Blue:'#547796',Black:'#343a35',Red:'#ab5141'};
const programs=[{"race":1,"entry_fee":200,"ages":[2],"previous_wins":"any","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":0,"prizes":[1500,1000,600,300]},{"race":2,"entry_fee":200,"ages":[2,3,4,5],"previous_wins":"any","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":0,"prizes":[2000,1000,500]},{"race":3,"entry_fee":200,"ages":[2,3,4,5],"previous_wins":"none","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":0,"prizes":[2500,1500,1000,500]},{"race":4,"entry_fee":500,"ages":[3,4,5],"previous_wins":"any","only_three_year_olds_move_in_round_one":true,"maiden_head_start_fields":0,"prizes":[10000,5000,2000,1000]},{"race":5,"entry_fee":200,"ages":[2,3,4,5],"previous_wins":"none","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":0,"prizes":[3000,2000,1000,800,500,300]},{"race":6,"entry_fee":1000,"ages":[3],"previous_wins":"any","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":0,"prizes":[25000,10000,5000,2000]},{"race":7,"entry_fee":1000,"ages":[2,3,4,5],"previous_wins":"any","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":3,"prizes":[10000,5000,3000,1500]},{"race":8,"entry_fee":1500,"ages":[4],"previous_wins":"any","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":0,"prizes":[40000,15000,10000,5000]},{"race":9,"entry_fee":1000,"ages":[2,3,4,5],"previous_wins":"none","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":0,"prizes":[15000,10000,5000,3000,2000]},{"race":10,"entry_fee":2000,"ages":[2,3,4,5],"previous_wins":"at-least-one","only_three_year_olds_move_in_round_one":false,"maiden_head_start_fields":0,"prizes":[100000,25000,10000,5000]}],cards=new Map([{"name":"Caruso","color":"Blue","age":2,"movement":[1,2,3,3,4,2,4,3,1,3,2,4]},{"name":"Tristan","color":"Black","age":2,"movement":[4,3,2,2,2,3,2,4,2,3,1,4]},{"name":"Figaro","color":"White","age":2,"movement":[4,3,2,3,2,3,4,1,4,3,2,1]},{"name":"Rigoletto","color":"Yellow","age":2,"movement":[3,2,3,4,4,2,3,1,1,3,2,4]},{"name":"Isolde","color":"Red","age":2,"movement":[4,1,2,3,3,4,2,3,1,4,2,3]},{"name":"Orkan","color":"Blue","age":3,"movement":[2,3,5,4,1,3,2,4,5,1,2,4]},{"name":"Rapid","color":"Black","age":3,"movement":[5,2,1,3,4,1,5,2,4,3,5,1]},{"name":"Vitesse","color":"White","age":3,"movement":[3,4,5,2,1,3,2,4,5,1,2,4]},{"name":"Comet","color":"Yellow","age":3,"movement":[5,3,4,2,1,5,1,3,2,4,5,1]},{"name":"Rusch","color":"Red","age":3,"movement":[4,5,1,2,3,4,4,5,3,2,1,2]},{"name":"Avalon","color":"Blue","age":4,"movement":[1,3,5,2,4,6,4,3,6,2,1,6]},{"name":"Whispering","color":"Black","age":4,"movement":[2,3,4,5,6,1,1,2,3,4,5,6]},{"name":"Solitude","color":"White","age":4,"movement":[6,1,3,3,5,5,2,2,4,4,6,1]},{"name":"Sweet Sue","color":"Yellow","age":4,"movement":[6,6,5,5,3,3,2,1,1,2,4,4]},{"name":"Rose Room","color":"Red","age":4,"movement":[3,3,3,3,3,3,6,6,3,3,6,1]},{"name":"Cassiopeja","color":"Blue","age":5,"movement":[3,4,5,6,3,3,4,5,6,3,3,3]},{"name":"Castor","color":"Black","age":5,"movement":[1,1,4,6,5,5,5,5,3,5,5,3]},{"name":"Aldebaran","color":"White","age":5,"movement":[6,2,3,3,4,4,5,5,6,6,6,2]},{"name":"Rigel","color":"Yellow","age":5,"movement":[6,6,6,1,3,6,4,5,6,2,3,4]},{"name":"Pollux","color":"Red","age":5,"movement":[1,1,4,6,5,5,5,5,5,5,5,1]}].map(h=>[h.name,h]));
const markerValues=[100,200,500,1000];
// Optional or choice-bearing Chance effects from data/chance-cards.tsv.
function cardPrompt(id){
 if(id===5)return 'You may buy one available horse for half its value with cash on hand.';
 if(id>=10&&id<=12)return 'Take one extra transaction or loan action, or pass.';
 if(id===13)return 'Choose an available horse you can buy with the cash you hold.';
 if(id===14)return 'Choose a free three-year-old from the bank when available.';
 if(id===17)return 'You may sell one of your healthy horses outside this race to the bank.';
 if(id===18)return 'The agency acquires your most valuable eligible horse for 10,000 kr. Choose between horses of equal value when offered.';
 if(id>=20&&id<=24)return 'The tip offers a 1,000 kr. wager on '+['blue','black','white','yellow','red'][id-20]+'. You may keep the stake.';
 if(id===25)return 'You may take one step on the loan schedule.';
 if(id===29||id===30)return 'You may sell one eligible asset. Racing and sick horses are unavailable.';
 return 'Choose how your stable responds to the card.';
}

let latest={menu:null,busy:false,history:[],seat:0,canUndo:false,finishedRaces:0}, lastTurn=null;
const stateOf=()=>latest.menu?.state||{};
const stable=(seat,you=latest.seat??0)=>seat===you?'Your stable':'Seat '+seat;
const compactOwner=owner=>{const m=/^Player\(([0-2])\)$/.exec(String(owner));return m?stable(Number(m[1])):owner==='Bank'?'Bank':null;};
function heading(where,tag,text){const h=node(tag,text);where.append(h);return h;}
function para(where,text,cls='sub'){if(text)where.append(node('p',text,cls));}
function facts(where,rows){const list=node('dl',null,'fact-list');for(const [k,v] of rows)if(v!=null&&v!==''){list.append(node('dt',k),node('dd',v));}if(list.children.length)where.append(list);}
function disclose(where,label){const details=node('details'),summary=node('summary',label,'summary-label');details.append(summary);where.append(details);return details;}
function open(id){const d=$(id);if(!d.open)d.showModal();}
function newGame(){if((latest.menu||latest.seed!=null)&&latest.menu?.status!=='terminal')open('restart');else call('start');}
function move(id,button){if(latest.busy||latest.error||!latest.menu?.actions?.some(a=>a.id===id)||latest.menu.seat!==(latest.seat??0))return;if(button)button.disabled=true;call('choose',id);}
function phaseInfo(m){
 const text=String(m.phase??''),stage=m.state?.event||'';
 if(text==='entry')return ['Race entries','Choose your runners','Pay the entry fee for each horse you register.'];
 if(text==='manage1')return ['Management','Manage your stable','You may take up to two actions of different types. Your choice here determines what you can do next.'];
 if(text==='manage2')return ['Management','Your second action','Choose a different action type or finish management.'];
 if(text==='bet')return ['Totalisator','Place your bets','Put each available marker on a color or keep it unused.'];
 if(text==='jockey')return ['Jockey assignment','Choose a rider','Choose which entrant gets your star jockey for this race.'];
 if(text==='insurance')return ['Stable insurance','Insure your horses?','A premium of 500 kr. covers your stable for the race.'];
 if(text.startsWith('order'))return ['On the track','Choose who moves first','The race ends as soon as the first horse finishes.'];
 if(text.startsWith('sale'))return ['Settlement','Raise cash for the bill',stage.startsWith('Seat ')?stage:'Choose an asset to sell to meet the outstanding payment.'];
 if(text.startsWith('card')){const red=/^Chance card (\d+)/.exec(stage);return ['Card decision',red?stage.split(':')[0]:'Resolve the card',red?cardPrompt(Number(red[1])):stage.includes('needs ')?stage:m.actions?.some(a=>a.label.includes('avoid the fall'))?'Your star jockey can ignore Galop card 15. Accepting the fall makes the horse wait for the others to catch up.':'Choose how your stable responds.'];}
 return ['Your turn','Choose your move',stage&&stage!==text?stage:''];
}
function hero(m,terminal){
 const pristine=!m, human=latest.seat??0, race=m?.race||1;
 document.body.classList.toggle('live',!pristine);
 $('eyebrow').textContent=pristine?'Klassisk Derby · 2023':terminal?'Final accounts':'Race '+String(race).padStart(2,'0')+' / 10';
 $('headline').textContent=pristine?'Race day':terminal?'The result':(names[race]||'Race day');
 $('deck').textContent=pristine?'Run your stable through ten races against two computer opponents.':terminal?'The stables have settled their accounts.':('You manage seat '+human+' against two computer-run stables.');
 $('hero-controls').replaceChildren();if(pristine){const start=action(latest.busy?'Starting…':'Start new game',newGame,'primary');start.disabled=!!latest.busy;$('hero-controls').append(start);}
 show('new-game',!!m);$('new-game').disabled=!!latest.busy;$('log-open').disabled=!(latest.history?.length||latest.summaries?.length);
 const p=$('progress');p.hidden=pristine;p.replaceChildren();if(pristine)return;
 const count=Number.isInteger(latest.finishedRaces)?latest.finishedRaces:(m.completed_races??Math.max(0,race-1)),n=Math.min(10,Math.max(0,count));
 const track=node('ol',null,'race-strip');track.setAttribute('aria-hidden','true');for(let i=1;i<=10;i++)track.append(node('li',null,i<=n?'done':i===race&&!terminal?'current':''));
 p.append(node('span',n+' of 10 races settled','progress-label'),track);
}
function holdings(list){
 const counts=new Map();for(const text of list||[]){const key=String(text).replace(/ \(slot \d+\)$/,'');counts.set(key,(counts.get(key)||0)+1);}
 return [...counts].map(([key,num])=>num===1?key:key+' × '+num).join(', ');
}
function accounts(m){
 const state=m.state||{},s=$('stables');s.replaceChildren();
 if(!Array.isArray(state.seats)){s.hidden=true;return;}s.hidden=false;
 heading(s,'h2','Stable accounts');const t=node('table',null,'accounts');t.setAttribute('aria-label','Cash and debt in kroner and shares held by stable');const header=t.createTHead().insertRow();
 for(const k of ['Stable','Cash','Debt','Shares']){const th=node('th',k);th.scope='col';header.append(th);}
 const body=t.createTBody();for(const p of state.seats){const r=body.insertRow(),name=node('th',stable(p.seat));name.scope='row';r.append(name);for(const k of ['cash','debt','shares'])r.append(node('td',Number.isFinite(p[k])?digits(p[k]):'—'));
 const more=[p.eliminated?'Eliminated':null,p.insured?'Insured':null,Array.isArray(p.holdings)?holdings(p.holdings)||'No assets':null].filter(Boolean);
 if(more.length){const rr=body.insertRow();rr.className='hold-row';const td=rr.insertCell();td.colSpan=4;td.textContent=more.join(' · ');}
 }s.append(t);
 if(Number.isFinite(state.pot)){const b=node('div',null,'toto');b.append(node('span','Toto balance'),node('strong',money(state.pot),'sum'));s.append(b);}
}
function programme(m){
 const spec=programs.find(p=>p.race===m.race),s=$('race-card');s.replaceChildren();s.hidden=!spec;if(!spec)return;
 heading(s,'h2','Race programme');
 const entry=spec.ages.length===4?'All ages':spec.ages.join(', ')+' years old';
 facts(s,[['Eligibility',entry+(spec.previous_wins==='none'?' · maiden horses':spec.previous_wins==='at-least-one'?' · previous winners':'')],['Entry fee',money(m.state?.entry_fee_kr??spec.entry_fee)+' per horse'],['First prize',money(spec.prizes[0])],['Handicap',spec.only_three_year_olds_move_in_round_one?'Only three-year-olds move in round one':spec.maiden_head_start_fields?'Maidens start '+spec.maiden_head_start_fields+' fields ahead':null]]);
 const pool=m.state?.horses;if(!Array.isArray(pool)||!pool.length)return;
 const register=disclose(s,'Horse register ('+pool.length+')'),list=node('ul',null,'inventory');
 for(const h of pool){const row=node('li'),dot=node('span',null,'silk');dot.style.backgroundColor=colors[h.color]||'#9aa595';row.append(dot,node('b',h.name),node('small',' · '+[h.color,compactOwner(h.owner),h.age+' years',h.wins+(h.wins===1?' win':' wins'),money(h.value_kr),h.sick?'sick':null].filter(Boolean).join(' · ')));list.append(row);}
 register.append(list);
}
function racePanel(m){
 const st=m.state||{},tr=st.race_state,rs=Array.isArray(st.positions)?st.positions:[],s=$('race-panel'),entries=Array.isArray(st.entries)?st.entries:[];
 s.replaceChildren();s.hidden=!(rs.length||entries.length||tr||st.bets?.length);if(s.hidden)return;
 heading(s,'h2',tr?'On the track':'The field');if(tr)para(s,'Round '+tr.round+(rs[tr.current_slot]?' · Current slot: '+rs[tr.current_slot].horse:''));else if(!rs.length)para(s,'Entries in starting-stable order.');
 if(rs.length){if(tr)para(s,'Each bar measures distance on that horse’s lane.','small');for(const r of rs){const card=cards.get(r.horse),h=st.horses?.find(h=>h.name===r.horse)||{},age=h.age??card?.age,goal={2:32,3:36,4:40,5:44}[age],color=h.color??card?.color;
 const row=node('div',null,'horse-row'),head=node('div',null,'horse-head'),left=node('span'),dot=node('span',null,'silk');dot.style.backgroundColor=colors[color]??'#859584';left.append(dot,node('b',r.horse));head.append(left,node('span','Field '+r.field+(goal?' of '+goal:'')));row.append(head);
 if(goal){const line=node('div',null,'horse-line'),fill=node('div',null,'horse-fill');fill.style.width=Math.min(100,Math.max(0,100*r.field/goal))+'%';line.setAttribute('aria-hidden','true');line.append(fill);row.append(line);}
 const extras=[color,compactOwner(h.owner),r.status!=='Running'?r.status:null,r.star?'Star jockey':null,r.steady?'Steady speed':null,r.skip?'Skips next move':null,r.waiting&&r.waiting!=='Free'?'Waiting · '+r.waiting:null,tr&&r.status==='Running'&&card?.movement?'Printed move '+card.movement[(tr.round-1)%12]:null].filter(Boolean);
 row.append(node('div',extras.join(' · '),'horse-ticks'));s.append(row);}
 }else if(entries.length)facts(s,entries.map((hs,i)=>[stable(st.seat_order?.[i]??i),hs.join(', ')||'No entry']));
 if(Array.isArray(st.bets)&&st.bets.length){const d=disclose(s,'Personal bets ('+st.bets.length+')');facts(d,st.bets.map(b=>[stable(b.seat),money(b.kr)+' on '+b.color]));}
 if(tr){const d=disclose(s,'Public card decks');for(const [name,deck] of [['Galop',tr.galop],['Chance',tr.chance]])if(deck)facts(d,[[name+' unseen',Array.isArray(deck.unseen_cards)?deck.unseen_cards.length+' cards':null],['Bottom order',deck.known_bottom?.join(' → ')||'Empty'],['Held',deck.held?.join(', ')||'None']]);}
}
function moveList(where,actions){
 const box=node('div'),list=node('div',null,'move-list');let query=null,remaining=12,more=null,count=null;
 const draw=()=>{const terms=(query?.value||'').toLocaleLowerCase().trim().split(/\s+/).filter(Boolean),matches=actions.filter(a=>terms.every(w=>a.label.toLocaleLowerCase().includes(w)));
 list.replaceChildren();for(const a of matches.slice(0,remaining)){const b=action(a.label,()=>move(a.id,b),'move');list.append(b);}
 if(!matches.length)para(list,'No matching moves. Try a different search.');
 if(count)count.textContent=matches.length+' of '+actions.length+' legal moves';if(more)more.hidden=matches.length<=remaining;};
 if(actions.length>12){const label=node('label','Find a legal move','search-label');query=node('input',null,'search-field');query.type='search';query.placeholder='Search by action, horse or color';label.append(query);count=node('div',null,'small');count.setAttribute('aria-live','polite');query.oninput=()=>{remaining=12;draw();};box.append(label,count);}
 box.append(list);if(actions.length>12){more=action('Show more moves',()=>{remaining+=24;draw();},'quiet-button more-moves');box.append(more);}where.append(box);draw();
}
function betEditor(where,actions){
 const clean=parts=>markerValues.map(v=>parts[v]||'').join('|'),offers=new Map(),allColors=new Set();
 for(const a of actions){const parts={};if(a.label!=='Place no bet')for(const part of a.label.split(', ')){const found=/^(100|200|500|1000) kr\. on (Blue|Black|White|Yellow|Red)$/.exec(part);if(!found||parts[found[1]])return false;parts[found[1]]=found[2];allColors.add(found[2]);}offers.set(clean(parts),a.id);}
 if(offers.size!==actions.length||!allColors.size)return false;
 const selection={},grid=node('div',null,'bets-editor'),line=node('div',null,'stake-row'),summary=node('span',null,'small'),commit=action('Place bet',()=>{const id=offers.get(clean(selection));if(id!==undefined)move(id,commit);},'primary');
 function update(){const id=offers.get(clean(selection)),total=markerValues.reduce((n,v)=>n+(selection[v]?v:0),0);commit.textContent=total?'Place bet':'Place no bet';commit.disabled=id===undefined;summary.textContent=id===undefined?'This allocation exceeds your legal betting options.':'Stake '+money(total);}
 for(const value of markerValues){const label=node('label',money(value)),select=node('select',null,'choice-select'),unused=node('option','Unused');unused.value='';select.append(unused);for(const color of allColors){const opt=node('option',color);opt.value=color;select.append(opt);}select.onchange=()=>{selection[value]=select.value;update();};label.append(select);grid.append(label);}
 where.append(grid);line.append(summary,commit);where.append(line);update();const details=disclose(where,'All '+actions.length+' legal allocations');moveList(details,actions);return true;
}
function welcome(){
 const d=$('decision');d.replaceChildren();const h=heading(d,'h2','Your stable');h.id='decision-title';
 para(d,'Register your horses, place bets and invest the proceeds. The stable with the greatest final wealth wins.');
 const cards=node('div',null,'preflight');
 for(const [name,detail] of [['Opening deal','One two-year-old and 2,000 kr. of borrowed cash.'],['Your opponents','Two computer stables make their own decisions.']]){const item=node('div');item.append(node('b',name),node('p',detail));cards.append(item);}
 d.append(cards);for(const id of ['race-card','stables','race-panel'])show(id,false);
}
function moneySixths(n){if(!Number.isSafeInteger(n))return 'Unavailable';const frac=['','⅙','⅓','½','⅔','⅚'][Math.abs(n)%6];return (n<0?'−':'')+digits(Math.floor(Math.abs(n)/6))+frac+' kr.';}
function finalAccounts(m){
 const d=$('decision');d.replaceChildren();const utilities=m.utility_sixths||[],winners=utilities.map((u,i)=>u>0?i:null).filter(i=>i!==null),human=latest.seat??0;
 let headline=winners.includes(human)?(winners.length>1?'You share first place':'Your stable wins'):winners.length===1?stable(winners[0])+' wins':'The stables share first place';
 const h=heading(d,'h2',headline);h.id='decision-title';para(d,'Final wealth includes the settlement of assets, debts and the Toto balance.');
 const sorted=(m.wealth_sixths||[]).map((w,i)=>({w,i,qualified:!Array.isArray(m.active_seats)||m.active_seats.includes(i)})).sort((a,b)=>Number(b.qualified)-Number(a.qualified)||b.w-a.w);
 const table=node('ol',null,'standings');for(const {w,i,qualified} of sorted){const li=node('li',null,winners.includes(i)?'first':'');li.append(node('span',stable(i)+(winners.includes(i)?' · First place':!qualified?' · Eliminated':'')),node('b',moneySixths(w)));table.append(li);}d.append(table);
 if(Number.isFinite(m.toto))facts(d,[['Final Toto balance',money(m.toto)]]);
 const foot=node('div',null,'decision-foot');foot.append(action('Play again',()=>call('start'),'primary'));if(latest.canUndo)foot.append(action('Undo last move',()=>call('undo')));d.append(foot);
 if(latest.summaries?.length){heading(d,'h3','Race results');resultList(d);}
 for(const id of ['race-panel','race-card','stables'])show(id,false);
}
function decision(m){
 const d=$('decision');d.replaceChildren();const info=phaseInfo(m),isHuman=m.seat===(latest.seat??0),busy=latest.busy||!isHuman;
 para(d,info[0],'kicker');const h=heading(d,'h2',busy?'Playing the turn…':info[1]);h.id='decision-title';
 para(d,busy?'The game is resolving moves before your next decision.':info[2]);
 const own=stateOf().seats?.find(s=>s.seat===(latest.seat??0));if(!busy&&m.phase==='entry'&&Number.isFinite(m.state?.entry_fee_kr))para(d,'Entry fee '+money(m.state.entry_fee_kr)+' per horse'+(own?' · Your cash '+money(own.cash):'')+'.','small');
 if(!busy&&!latest.error){const actions=Array.isArray(m.actions)?m.actions:[];if(!(m.phase==='bet'&&actions.length>5&&betEditor(d,actions)))moveList(d,actions);}
 if(!busy&&Number.isInteger(m.policy_action_id)){const pick=m.actions?.find(a=>a.id===m.policy_action_id);if(pick){const hint=disclose(d,'Computer policy choice');para(hint,pick.label+' · Selected by the fixed continuation policy.');}}
 const f=node('div',null,'decision-foot');f.append(node('span',latest.storageWarning?'Session only':latest.busy?'Resolving turn…':'Saved on this device · Deal '+String(latest.seed??'—'),'small'));const undo=action('Undo last move',()=>call('undo'));undo.disabled=!latest.canUndo||latest.busy;f.append(undo);d.append(f);
}
function frontier(m){const d=$('decision');d.replaceChildren();const h=heading(d,'h2','Game paused');h.id='decision-title';para(d,m.reason||'The engine could not finish this continuation.');const foot=node('div',null,'decision-foot');if(latest.canUndo)foot.append(action('Undo last move',()=>call('undo')));foot.append(action('New game',newGame));d.append(foot);for(const id of ['stables','race-card','race-panel'])show(id,false);}
function resultText(row){const outcome=row.status==='cancelled'?'Cancelled':row.status==='abandoned'?'Abandoned':row.winner?row.winner+' won':'Race played';
 return [outcome,Number.isInteger(row.round)?'round '+row.round:null,Number.isFinite(row.odds)?'gross payout '+row.odds+'×':null].filter(Boolean).join(' · ');}
function resultList(where){const list=node('ol',null,'race-results');for(const row of latest.summaries??[]){const item=node('li');item.append(node('strong','Race '+row.race),node('span',resultText(row)+(Number.isFinite(row.toto)?' · Toto '+money(row.toto):'')));list.append(item);}where.append(list);}
function recap(){const section=$('recap'),rows=latest.summaries??[];section.replaceChildren();section.hidden=!rows.length;if(!rows.length)return;const row=rows[rows.length-1],line=node('span');line.append(node('strong','Race '+row.race+' result'),document.createTextNode(' · '+resultText(row)));section.append(line,action('All results',()=>{log();open('journal');}));}
function log(){
 const b=$('log-body');b.replaceChildren();const list=Array.isArray(latest.history)?latest.history:[];
 if(latest.summaries?.length){heading(b,'h3','Race results');resultList(b);if(list.length)heading(b,'h3','Decisions');}
 if(!list.length){if(!latest.summaries?.length)para(b,'Decisions will appear here as the game progresses.');return;}
 const groups=new Map();for(const e of list){if(!groups.has(e.race))groups.set(e.race,[]);groups.get(e.race).push(e);}
 for(const [race,rows] of [...groups].reverse()){const block=node('details');block.open=b.children.length===0;block.append(node('summary','Race '+race+' · '+rows.length+(rows.length===1?' decision':' decisions'),'journal-race'));const ol=node('ol',null,'log-list');for(const e of rows){const li=node('li');li.append(node('small',stable(e.seat)+(e.auto?' · Auto':'')),node('span',e.label));ol.append(li);}block.append(ol);b.append(block);}
}
function analysisPanel(menu){
 const panel=$('analysis'),view=latest.analysis,actions=menu?.actions||[];
 panel.replaceChildren();panel.hidden=menu?.status!=='menu'||actions.length<2||menu.seat!==latest.seat||!!latest.busy;if(panel.hidden)return;
 const top=node('div',null,'panel-head');heading(top,'h2','Move analysis');panel.append(top);
 if(!view||view.status==='error'){
  const go=action(view?.status==='error'?'Try again':'Compare moves',()=>call('analyze'));top.append(go);
  if(view?.status==='error')para(panel,view.error||'The analysis could not finish.');else para(panel,'Compare your chance of winning the ten-race game before making a move.');
  return;
 }
 if(view.status==='working'){top.append(action('Cancel',()=>call('cancelAnalysis')));const report=node('p','Evaluating legal moves. You can keep playing while the calculation runs.','sub');report.setAttribute('role','status');panel.append(report);return;}
 const data=view.data;if(!data||!Array.isArray(data.actions)||!data.actions.length){para(panel,'No action values were returned.');top.append(action('Try again',()=>call('analyze')));return;}
 const sampled=String(data.status||'').startsWith('estimated'),bounded=String(data.status||'').startsWith('bounded'),certified=String(data.status||'').startsWith('certified');
 const label=sampled?'Estimated · fixed policies':bounded?'Bounded · conditional':certified?'Certified · conditional':'Exact · conditional';
 const status=node('p',label,'analysis-state');status.setAttribute('role','status');panel.append(status);
 const ref=data.actions.find(a=>a.id===data.reference_id),pick=data.actions.find(a=>a.id===data.recommended_id);
 const scope=sampled?'The estimate follows fixed policies after this decision.':String(data.model||'').includes('fixed')?'The comparison holds the later policies fixed.':'Values use the continuation model for this position.';
 let recommendation=pick?(sampled?'Sample preference: ':'Recommended move: ')+pick.label:(bounded?'The available bounds leave the best move open.':'No single recommendation was returned.');
 para(panel,recommendation);const samples=data.samples_per_action??data.paired_trials_per_action??view.samples,confidence=data.simultaneous_confidence??data.confidence;
 let note=scope+' Changes are percentage points against '+(ref?.label||'the reference move')+'.';
 if(sampled){if(Number.isInteger(samples))note+=' '+digits(samples)+' trials per move.';note+=Number.isFinite(confidence)?' Ranges show '+Math.round(confidence*100)+'% simultaneous uncertainty intervals.':' Ranges show the reported uncertainty intervals.';}
 if(!sampled&&bounded)note+=' Ranges bound the unresolved value.';
 para(panel,note,'small');const final=node('div');panel.append(final);const table=node('table',null,'analysis-table'),h=table.createTHead().insertRow();
 for(const name of ['Legal move','Game win chance','Change vs reference','Expected wealth']){const th=node('th',name);th.scope='col';h.append(th);}
 const body=table.createTBody(),fmt=n=>new Intl.NumberFormat('en-GB',{minimumFractionDigits:2,maximumFractionDigits:2}).format(n),win=n=>fmt(100*n)+'%',delta=n=>(n>0?'+':'')+fmt(n)+' pp';
 const line=(td,value,interval,fn,caption)=>{td.dataset.caption=caption;const band=Array.isArray(interval)&&interval.length===2&&interval.every(Number.isFinite);if(Number.isFinite(value))td.append(node('span',fn(value)));else if(!band)td.append('Unavailable');if(band&&(sampled||!Number.isFinite(value)))td.append(node('small',fn(interval[0])+' to '+fn(interval[1]),'analysis-band'));};
 let page=0,query='';
 const tools=node('div',null,'analysis-tools'),search=node('input',null,'search-field');search.type='search';search.placeholder='Filter by move, horse or color';search.setAttribute('aria-label','Filter the move comparison');if(data.actions.length>12)tools.append(search);final.append(tools,table);
 const foot=node('div',null,'analysis-pager'),count=node('span',null,'small'),prev=action('Previous',()=>{page--;paint();}),next=action('Next',()=>{page++;paint();});foot.append(prev,count,next);final.append(foot);
 function paint(){
  const words=query.trim().toLocaleLowerCase().split(/\s+/).filter(Boolean),rows=data.actions.filter(a=>words.every(w=>String(a.label).toLocaleLowerCase().includes(w)));
  page=Math.max(0,Math.min(page,Math.ceil(rows.length/12)-1));const first=page*12;body.replaceChildren();
  for(const a of rows.slice(first,first+12)){const tr=body.insertRow(),name=node('th',a.label);name.scope='row';if(a.id===data.reference_id)name.append(node('small','Reference','analysis-band'));tr.append(name);
   const wp=tr.insertCell(),diff=tr.insertCell(),estate=tr.insertCell();line(wp,a.win_probability,a.win_interval,win,'Game win chance');line(diff,a.delta_pp,a.delta_interval_pp,delta,'Change vs reference');estate.dataset.caption='Expected wealth';estate.textContent=Number.isFinite(a.expected_final_wealth_kr)?money(a.expected_final_wealth_kr):'Unavailable';
  }
  foot.hidden=data.actions.length<=12;count.textContent=rows.length?(first+1)+'–'+Math.min(first+12,rows.length)+' of '+rows.length:'No matching moves';prev.disabled=page===0;next.disabled=first+12>=rows.length;
 }
 search.oninput=()=>{query=search.value;page=0;paint();};paint();
}

function render(model={}){
 const previous=latest;
 const oldTurn=lastTurn;latest={...model,seat:model.seat??0,history:model.history??[]};const m=latest.menu,terminal=m?.status==='terminal';lastTurn=m?m.race+'/'+m.phase+'/'+m.seat+'/'+(m.answers_consumed??model.history?.length??0):null;
 if(m&&previous.menu===m&&previous.busy===latest.busy&&previous.error===latest.error&&previous.storageWarning===latest.storageWarning&&previous.analysis!==latest.analysis&&oldTurn===lastTurn){analysisPanel(m);return;}
 hero(m,terminal);recap();const live=$('live-region');live.replaceChildren();
 if(model.storageWarning){const warning=node('p',model.storageWarning,'notice');live.append(warning);}
 if(model.error){const alert=node('div',null,'notice');alert.setAttribute('role','alert');alert.append(node('span',String(model.error.message??model.error)),action('Retry',()=>call('retry')));live.append(alert);}
 if(!m)welcome();else if(terminal)finalAccounts(m);else if(m.status==='frontier')frontier(m);else{decision(m);racePanel(m);accounts(m);programme(m);}
 analysisPanel(m);if($('journal').open)log();
 if(oldTurn&&oldTurn!==lastTurn&&!model.busy&&!$('journal').open&&!$('restart').open){const h=$('decision-title');h.tabIndex=-1;h.focus({preventScroll:true});}
}
$('new-game').onclick=newGame;$('confirm-new').onclick=()=>{$('restart').close();call('start');};
$('log-open').onclick=()=>{log();open('journal');};
document.querySelectorAll('[data-close]').forEach(b=>b.onclick=()=>$(b.dataset.close).close());
window.DerbyView={render};render(latest);
})();
