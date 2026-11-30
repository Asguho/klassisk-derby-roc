"""Check standalone local practice, keyboard operation, imports, export and phone layout."""
import argparse
import csv
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from playwright.sync_api import sync_playwright, expect

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('html',type=Path)
    parser.add_argument('--screenshots',type=Path)
    parser.add_argument('--estimated',type=Path,help='An additional estimated action-table fixture')
    args=parser.parse_args()
    # The managed Chromium policy blocks file URLs; serve only the artifact itself.
    html=args.html.read_text()
    url='http://127.0.0.1/derby-practice.html'
    with sync_playwright() as p, TemporaryDirectory() as temp:
        browser=p.chromium.launch(executable_path='/usr/bin/chromium',args=['--no-sandbox','--disable-dev-shm-usage'])
        tab=browser.new_page(viewport=dict(width=1440,height=1024),device_scale_factor=1)
        errors=[];requests=[]
        tab.route(url,lambda route: route.fulfill(status=200,content_type='text/html;charset=utf-8',body=html))
        tab.on('pageerror',lambda e:errors.append(str(e)))
        tab.on('request',lambda r:requests.append(r.url) if r.url != url and r.url.startswith(('http:','https:')) else None)
        tab.goto(url)
        tab.evaluate('document.fonts.ready')
        assert tab.title()=='Klassisk Derby · Strategy practice'
        assert tab.locator('#title').inner_text()=='Who moves first?'
        assert tab.locator('#check').is_disabled() and tab.locator('#result').is_hidden()
        tab.locator('#main').focus();tab.keyboard.press('Tab');assert tab.locator('#case-list button').first.evaluate('n => n === document.activeElement')
        if args.screenshots:
            args.screenshots.mkdir(exist_ok=True,parents=True);tab.screenshot(path=args.screenshots/'desktop.png')
        tab.get_by_role('radio',name='Move Caruso first').focus();tab.keyboard.press('Space')
        tab.keyboard.press('Tab');tab.keyboard.press('Enter')
        assert tab.locator('#result').is_visible() and tab.locator('#result-title').inner_text()=='A higher win chance was available'
        assert '73.99 pp' in tab.locator('#verdict').inner_text()
        tab.locator('#again').click();tab.get_by_role('radio',name='Move Tristan first').check();tab.locator('#check').click()
        assert tab.locator('#result-title').inner_text()=='Highest win chance' and '+73.99 pp' in tab.locator('#metrics').inner_text()
        tab.locator('#next').click()
        assert 'black' in tab.locator('#title').inner_text()
        tab.locator('#options input').nth(1).check();tab.locator('#check').click()
        assert tab.locator('#result-title').inner_text()=='Tied on win chance' and 'wealth tie-break' in tab.locator('#verdict').inner_text()
        tab.locator('#next').click();tab.locator('#options input').first.check();tab.locator('#check').click()
        assert tab.locator('#result-title').inner_text()=='Highest win chance'
        with tab.expect_download() as result_table: tab.locator('#table-export').click()
        exported=Path(temp)/'actions.csv';result_table.value.save_as(exported)
        with exported.open(encoding='utf-8-sig') as file:
            actions=list(csv.DictReader(file))
        assert len(actions)==2 and {r['win_exact'] for r in actions}=={'0','1'}
        tab.locator('#history-tab').click()
        assert '4 recorded decisions' in tab.locator('#history-count').inner_text()
        with tab.expect_download() as down: tab.locator('#export').click()
        out=Path(temp)/'saved.csv';down.value.save_as(out)
        rows=out.read_text(encoding='utf-8-sig').splitlines()
        assert len(rows)==5 and 'delta_exact_pp' in rows[0] and 'Who moves first?' in rows[1]
        raw=tab.locator('#cases').text_content();item=json.loads(raw)[0]
        item['actions'][0]['label']='<img src=x onerror="window.unsafe=true">'
        item['practice']['title']='Imported <test>'
        tab.locator('#file').set_input_files(dict(name='table.json',mimeType='application/json',buffer=json.dumps(item).encode()))
        tab.wait_for_function('document.querySelector("#title").textContent === "Imported <test>"')
        assert tab.locator('#options img').count()==0 and not tab.evaluate('Boolean(window.unsafe)')
        tab.locator('#file').set_input_files(dict(name='invalid.json',mimeType='application/json',buffer=b'{}'));tab.wait_for_function('document.getElementById("notice").textContent.startsWith("Import failed")')
        assert tab.locator('#title').inner_text()=='Imported <test>'
        tab.reload();tab.locator('#history-tab').click();assert '4 recorded decisions' in tab.locator('#history-count').inner_text()
        tab.set_viewport_size(dict(width=375,height=820));tab.locator('#practice-tab').click()
        tab.locator('#selector').select_option('2');assert 'Isolde' in tab.locator('#title').inner_text()
        assert tab.evaluate('document.documentElement.scrollWidth <= innerWidth')
        if args.screenshots:
            tab.evaluate('window.scrollTo(0,0)');tab.screenshot(path=args.screenshots/'mobile.png',full_page=True)
        tab.locator('#options input').nth(1).check();tab.locator('#check').click()
        assert tab.evaluate('document.documentElement.scrollWidth <= innerWidth')
        tab.locator('#selector').select_option('3')
        assert tab.locator('#title').inner_text()=='Enter Isolde in the opener?'
        tab.locator('#options input').nth(1).check();tab.locator('#check').click()
        assert '+1.44 pp' in tab.locator('#metrics').inner_text() and '−6.36 pp' in tab.locator('#metrics').inner_text()
        assert '2,048' in tab.locator('#context').inner_text() or '2048' in tab.locator('#context').text_content()
        assert '95%' in tab.locator('#objective').inner_text()
        bounded=json.loads(raw)[0];bounded['status']='bounded-conditional';bounded['recommended_id']=None;bounded.pop('practice',None)
        for action in bounded['actions']:
            action['win_lower_numerator']='0';action['win_upper_numerator']=bounded['win_denominator']
            action['wealth_lower_numerator']=None;action['wealth_upper_numerator']=None
        tab.locator('#file').set_input_files(dict(name='bounded.json',mimeType='application/json',buffer=json.dumps(bounded).encode()))
        tab.wait_for_function('!document.getElementById("form").hidden')
        tab.locator('#options input').first.check();tab.locator('#check').click()
        assert tab.locator('#result-title').inner_text()=='The bounds overlap'
        if args.estimated:
            tab.locator('#file').set_input_files(args.estimated)
            expect(tab.locator('#byline')).to_contain_text('Estimated')
            tab.locator('#options select').select_option(index=1);tab.locator('#check').click()
            assert 'sample' in tab.locator('#verdict').inner_text().lower()
            assert 'Sampling details' in tab.locator('#exact summary').inner_text()
        # Walk the complete bundled programme. Appended exercises can have either
        # a short radio group or a searchable menu. Inspect every result for a row.
        originals=json.loads(raw)
        for i,item in enumerate(originals):
            tab.locator('#selector').select_option(str(i))
            radios=tab.locator('#options input[type=radio]')
            if radios.count():
                radios.first.check()
            else:
                tab.locator('#options select').select_option(index=1)
            tab.locator('#check').click()
            expect(tab.locator('#result-title')).to_be_visible()
            assert tab.locator('#comparison tr').count()==min(12,len(item['actions']))
            assert tab.locator('#result .compare-box').evaluate('n=>n.scrollWidth<=n.clientWidth+1')
        assert not errors, errors
        assert not requests, requests
        print(f'Verified all {len(originals)} exercises, exact tie-break, keyboard, malformed imports, CSV, tab history and 375px layout. No external requests.')
        browser.close()
if __name__=='__main__': main()
