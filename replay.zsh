#!/bin/zsh
set -eu
cd "${0:A:h}"
python3 -Bu - <<'PY'
import json,csv
from pathlib import Path
from datetime import datetime
from decimal import Decimal as D,ROUND_HALF_UP
from collections import Counter
data=json.loads(Path('quotes.json').read_text(),parse_float=D)
snap=data['snapshot']
pools={p['symbol']:p for p in snap['rows'] if p['volume']>=1000}
assert {(p,n) for p in pools for n in (1,100,1000)}=={(r['symbol'],r['size']) for r in data['rows']}
assert len(data['rows'])==len(pools)*3
unit=10**9
def sol(n):
    return f'{D(n)/unit:.9f}'
def side(diff):
    return 'swap' if diff>0 else 'stake' if diff<0 else 'tie'
rows=[]
counts=Counter()
for item in data['rows']:
    symbol=item['symbol']
    pool=pools[symbol]
    size=item['size']
    amount=size*unit
    fee=-(-amount*int(pool['fee'])//int(pool['divisor']))
    stake=(amount-fee)*int(pool['total'])//int(pool['supply'])
    mark=int((pool['price']*unit).to_integral_value(rounding=ROUND_HALF_UP))*size
    timestamp=datetime.fromisoformat(item['at']).timestamp()
    row=dict(symbol=symbol,size=size,time=item['at'],stakeSlot=snap['slot'],priceAgeSeconds=int(timestamp-pool['asof']),
             markSOL=sol(mark),stakeSOL=sol(stake),markSide=side(mark-stake))
    counts['total']+=1
    if 'quote' not in item:
        counts['missing']+=1
        rows.append(row)
        continue
    q=item['quote']
    assert q['inputMint']==pool['mint'] and q['outputMint']=='So11111111111111111111111111111111111111112'
    assert int(q['inAmount'])==amount and q['swapMode']=='ExactIn' and q['slippageBps']==10
    out=int(q['outAmount'])
    floor=int(q['otherAmountThreshold'])
    assert floor==out-out*10//10000
    row.update(quoteSlot=q['contextSlot'],quoteSOL=sol(out),minimumSOL=sol(floor),quoteSide=side(out-stake),
               minimumSide=side(floor-stake),quoteMinusStakeSOL=sol(out-stake),minimumMinusStakeSOL=sol(floor-stake),
               venues=' / '.join(dict.fromkeys(step['swapInfo']['label'] for step in q['routePlan'])))
    counts['quoted']+=1
    counts['markChange']+=row['markSide']!=row['quoteSide']
    counts['floorChange']+=row['quoteSide']!=row['minimumSide']
    rows.append(row)
    print(symbol,size,row['markSide'],row['quoteSide'],row['minimumSide'],row['quoteMinusStakeSOL'])
with open('comparison.csv','w',newline='') as f:
    writer=csv.DictWriter(f,fieldnames=list(dict.fromkeys(k for r in rows for k in r)))
    writer.writeheader()
    writer.writerows(rows)
archive=dict(slot=snap['slot'],stamp=snap['stamp'],rows=rows)
Path('archive.js').write_text('const archive = '+json.dumps(archive,indent=2)+';\n')
print(counts)
PY
