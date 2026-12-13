#!/bin/zsh
set -eu
cd "${0:A:h}"
python3 -Bu - <<'PY'
import csv,json
from decimal import Decimal
from pathlib import Path
from playwright.sync_api import sync_playwright
rows=list(csv.DictReader(Path('comparison.csv').open()))
data=json.loads(Path('quotes.json').read_text())
ids={p['symbol']:p['id'] for p in data['snapshot']['rows']}
with sync_playwright() as driver:
    for engine,width in [('chromium',1280),('webkit',390),('firefox',800)]:
        browser=getattr(driver,engine).launch()
        page=browser.new_page(viewport={'width':width,'height':850})
        page.set_default_timeout(5000)
        page.goto(Path('index.html').resolve().as_uri())
        assert page.evaluate('snapshot')==data['snapshot']
        count=0
        for row in rows:
            page.locator('[data-id="'+ids[row['symbol']]+'"]').click()
            page.fill('#amount',row['size'])
            for field in ['mark','quote','minimum']:
                value=row.get(field+'SOL')
                if not value:continue
                if field!='mark':
                    page.select_option('#samples',row['size']+'-'+field)
                    assert page.input_value('#quote')==value
                    assert row['quoteSlot'] in page.inner_text('#quoteSource')
                actual=page.evaluate('''() => ['sale','net','threshold','result','explain'].map(k=>document.getElementById(k).textContent)''')
                def read(text):
                    return Decimal(text.replace(',','').split()[0])
                assert read(actual[0])==Decimal(value)
                assert read(actual[1])==read(actual[2])==Decimal(row['stakeSOL'])
                delta=Decimal(value)-Decimal(row['stakeSOL'])
                if delta==0:assert actual[3]=='Break-even'
                else:
                    assert read(actual[3])==abs(delta)
                    assert ('withdrawing stake' in actual[4])==(delta<0)
                count+=1
        page.fill('#quote','1.23')
        assert not page.input_value('#samples') and not page.inner_text('#quoteSource')
        page.select_option('#samples','100-quote')
        assert page.input_value('#amount')=='100'
        page.fill('#amount','99')
        assert not page.input_value('#samples') and not page.input_value('#quote')
        assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
        examples=[r for r in rows if r.get('minimumSOL')]
        if examples:
            example=next((r for r in examples if r['quoteSide']!=r['minimumSide']),examples[0])
            page.locator('[data-id="'+ids[example['symbol']]+'"]').click()
            page.select_option('#samples',example['size']+'-minimum')
            page.locator('#samples').blur()
        page.screenshot(path=engine+'.png',full_page=True)
        page.evaluate('snapshot.slot++; render()')
        assert page.locator('#sampleBox').is_hidden() and page.locator('#download').is_hidden()
        browser.close()
        print(engine,count,'comparisons matched')
PY
