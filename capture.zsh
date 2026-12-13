#!/bin/zsh
set -eu
cd "${0:A:h}"
/bin/zsh refresh.zsh
python3 -Bu - <<'PY'
from pathlib import Path
from urllib.request import urlopen
from urllib.parse import urlencode
from urllib.error import HTTPError
from datetime import datetime,timezone
import time,json
snapshot=json.loads(Path('snapshot.js').read_text().split('=',1)[1].strip().rstrip(';'))
dest='So11111111111111111111111111111111111111112'
def fetch(row,size):
    params=dict(inputMint=row['mint'],outputMint=dest,amount=size*10**9,slippageBps=10,swapMode='ExactIn')
    url='https://lite-api.jup.ag/swap/v1/quote?'+urlencode(params)
    for attempt in range(3):
        try:
            with urlopen(url,timeout=12) as response:
                quote=json.load(response)
            break
        except HTTPError as e:
            if e.code==400:
                return dict(url=url,unavailable=True,status=e.code)
            if e.code!=429 or attempt==2:raise
            time.sleep(max(12,int(e.headers.get('Retry-After','12'))))
    assert quote['inputMint']==row['mint'] and quote['outputMint']==dest
    assert int(quote['inAmount'])==params['amount'] and quote['swapMode']=='ExactIn'
    assert quote['slippageBps']==10 and 0<int(quote['otherAmountThreshold'])<=int(quote['outAmount'])
    return dict(url=url,quote=quote)
rows=[]
tokens=[r for r in snapshot['rows'] if r['volume']>=1000]
for row in tokens:
    for size in [1,100,1000]:
        result=fetch(row,size)
        at=datetime.now(timezone.utc).isoformat()
        rows.append(dict(symbol=row['symbol'],size=size,at=at,**result))
        path=Path('quotes.tmp')
        path.write_text(json.dumps(dict(snapshot=snapshot,rows=rows),indent=2))
        path.replace('quotes.json')
        print(row['symbol'],size,result.get('quote',{}).get('contextSlot'))
        time.sleep(1.15)
PY
