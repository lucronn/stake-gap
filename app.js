const get = id => document.getElementById(id);
const put = (id, value) => { get(id).textContent = value; };
const time = stamp => new Date(stamp*1000).toISOString().slice(11,19)+' UTC';
const volume = new Intl.NumberFormat('en-US',{notation:'compact', maximumFractionDigits:1});
const scale = 1000000000n;
const sol = n => Number(n)/1e9;
function display(lamports) {
  const whole = (lamports / scale).toLocaleString('en-US');
  const fraction = String(lamports % scale).padStart(9, '0').replace(/0+$/, '').padEnd(4, '0');
  return whole + '.' + fraction + ' SOL';
}

function stake(pool, amount) {
  const divisor = BigInt(pool.divisor);
  const fee = (amount * BigInt(pool.fee) + divisor - 1n) / divisor;
  const convert = n => n * BigInt(pool.total) / BigInt(pool.supply);
  return {gross:convert(amount), net:convert(amount-fee)};
}

function units(text) {
  if (!/^\d{1,10}(\.\d{0,9})?$/.test(text)) return null;
  const [whole, decimal=''] = text.split('.');
  return BigInt(whole)*scale + BigInt(decimal.padEnd(9,'0'));
}

const pools = snapshot.rows.map(row => {
  const {gross,net} = stake(row,scale);
  return {...row, gap:10000*(sol(net)/row.price-1), discount:sol(gross)>row.price};
}).sort((a,b)=>b.gap-a.gap);
let selected;

function calculate() {
  const pool = selected;
  const amount = units(get('amount').value);
  const manual = get('quote').value !== '';
  const quote = units(get('quote').value);
  const swapCost = units(get('swapCost').value || '0');
  const stakeCost = units(get('stakeCost').value || '0');
  const sample = get('samples').value;
  const basis = sample ? (sample.endsWith('minimum') ? 'Saved minimum' : 'Saved quote') : 'Your swap quote';
  put('basis',manual ? basis : 'Market estimate');
  if (swapCost === null || stakeCost === null || !amount || amount>BigInt(pool.supply) || (manual && !quote)) {
    for (const id of ['gross','net','fee','sale','threshold','result']) put(id,'—');
    put('explain','Use positive amounts, nonnegative costs and up to nine decimal places. Holdings cannot exceed the pool supply.');
    return;
  }
  const {gross,net} = stake(pool,amount);
  const sale = manual ? quote : BigInt(Math.round(pool.price*1e9))*amount/scale;
  const threshold = net - stakeCost + swapCost;
  const delta = threshold - sale;
  put('threshold', threshold < 0n ? 'Any positive quote wins' : display(threshold));
  put('sale',display(sale));
  put('gross',display(gross));
  put('fee',display(gross-net));
  put('net',display(net));
  put('result',delta ? display(delta < 0n ? -delta : delta) : 'Break-even');
  const usd = (Math.abs(sol(delta))*snapshot.usd).toLocaleString('en-US',{style:'currency',currency:'USD'});
  const side = delta>0?'withdrawing stake':manual?'swapping at that amount':'selling at the market estimate';
  put('explain',(delta ? 'About '+usd+' more by '+side+'. ' : 'Both values match. ')+
    'Stake may take an epoch or longer to become spendable. '+ (swapCost || stakeCost ? 'Includes entered costs.' : 'Extra costs set to zero.'));
}

function quoteOptions(pool) {
  const picker = get('samples');
  picker.replaceChildren(new Option('Use market estimate', ''));
  const matches = archive.slot === snapshot.slot && archive.stamp === snapshot.stamp;
  get("download").hidden = !matches;
  const entries = matches
    ? archive.rows.filter(row => row.symbol === pool.symbol && row.quoteSOL) : [];
  get('sampleBox').hidden = !entries.length;
  for (const row of entries) {
    for (const field of ['quote','minimum']) {
      const label = row.size + ' ' + pool.symbol + ' · ' + (field==='quote' ? 'Quoted output' : 'Minimum at 10 bp');
      const option = new Option(label, row.size + '-' + field);
      option.dataset.size = row.size;
      option.dataset.amount = row[field+'SOL'];
      option.dataset.time = row.time.slice(11,19);
      option.dataset.slot = row.quoteSlot;
      picker.add(option);
    }
  }
  clearSample();
}
function clearSample() {
  get('samples').value = '';
  put('quoteSource','');
}
get('samples').onchange = event => {
  const opt = event.target.selectedOptions[0];
  if (opt.value) {
    get('amount').value = opt.dataset.size;
    get('quote').value = opt.dataset.amount;
    put('quoteSource',opt.dataset.time+' UTC · Quote slot '+opt.dataset.slot);
  } else {
    get('quote').value = '';
    clearSample();
  }
  calculate();
};

function choose(pool) {
  quoteOptions(pool);
  selected = pool;
  for (const button of get('rows').children) {
    button.setAttribute('aria-pressed',button.dataset.id===pool.id);
  }
  put('symbol',pool.symbol);
  put('priceTime','Price at '+time(pool.asof));
  put('feeLabel','Pool fee ('+(10000*pool.fee/pool.divisor).toFixed(1)+' bp)');
  get('pool').href='https://explorer.solana.com/address/'+pool.pool;
  get('market').href='https://www.coingecko.com/en/coins/'+pool.id;
  for (const id of ['quote', 'swapCost', 'stakeCost']) get(id).value = '';
  calculate();
}

function render() {
  const data = pools.filter(p=>p.volume>=Number(get('volume').value));
  const erased = data.filter(p=>p.discount && p.gap<=0).length;
  const count = data.filter(p=>p.discount).length;
  const impact = erased ? 'Fees erase '+erased+' of those discounts.' : 'All retain a discount after the pool fee.';
  const summary = count+' of '+data.length+' tokens trade below gross stake value.';
  put('lead',data.length ? summary+(count?' '+impact:'') : 'No tokens meet this volume threshold. Choose a lower minimum.');
  const extent = Math.max(1,...data.map(p=>Math.abs(p.gap)));
  get('rows').replaceChildren();
  for (const pool of data) {
    const button = document.createElement('button');
    button.className='row';
    button.dataset.id=pool.id;
    button.innerHTML='<b></b><span class="track"><i></i></span><b></b><span></span>';
    const [name,track,net,usd] = button.children;
    name.textContent=pool.symbol;
    const width=49*Math.abs(pool.gap)/extent;
    const gain=pool.gap>=0;
    Object.assign(track.firstChild.style,{width:width+'%',left:(gain?50:50-width)+'%',background:gain?'#00766c':'#ba512c'});
    net.textContent=(gain?'+':'')+pool.gap.toFixed(1);
    net.className=gain?'pos':'neg';
    usd.textContent='$'+volume.format(pool.volume);
    button.onclick=()=>{
      choose(pool);
      if (matchMedia('(max-width:800px)').matches) get('calculator').scrollIntoView();
    };
    get('rows').append(button);
  }
  get('calculator').hidden=!data.length;
  if(data.length) choose(data.includes(selected)?selected:data[0]);
}

get('volume').onchange=render;
get('amount').oninput=()=>{clearSample();get('quote').value='';calculate();};
get('quote').oninput=()=>{clearSample();calculate();};
for (const id of ['swapCost', 'stakeCost']) get(id).oninput = calculate;
put('stamp',new Date(snapshot.stamp*1000).toISOString().slice(0,10)+' · '+time(snapshot.stamp));
put('block','Finalized slot '+snapshot.slot+' · Epoch '+snapshot.epoch+' · SOL $'+snapshot.usd);
put('coverage',pools.length+' pools verified · '+snapshot.skipped.length+' excluded before volume filter');
for (const [symbol,reason] of snapshot.skipped) {
  const li=document.createElement('li');
  li.textContent=symbol+' — '+reason;
  get('skips').append(li);
}
render();
