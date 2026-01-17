const APP = document.getElementById('app');
const LIST = document.getElementById('list');
const DETAILS = document.getElementById('details');
const SUBTITLE = document.getElementById('subtitle');
const TS = document.getElementById('timestamp');
const STATS = document.getElementById('stats');

const searchEl = document.getElementById('search');
const sortEl = document.getElementById('sort');
const closeBtn = document.getElementById('closeBtn');
const refreshBtn = document.getElementById('refreshBtn');

const moneyAmountEl = document.getElementById('moneyAmount');
const moneyAccountEl = document.getElementById('moneyAccount');
const btnSet = document.getElementById('btnSet');
const btnAdd = document.getElementById('btnAdd');
const btnRemove = document.getElementById('btnRemove');

const oxAmountEl = document.getElementById('oxAmount');
const btnOxRemove = document.getElementById('btnOxRemove');
const oxHint = document.getElementById('oxHint');

let players = [];
let me = null;
let lastTs = null;
let selected = null;

let token = null;
let cashFromOx = false;
let oxCashItem = 'money';

function escapeHtml(str){
  str = String(str ?? '');
  return str.replace(/[&<>"']/g, (m)=>({
    '&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#039;'
  }[m]));
}

function postNui(name, data={}){
  fetch(`https://${GetParentResourceName()}/${name}`, {
    method:'POST',
    headers:{'Content-Type':'application/json'},
    body: JSON.stringify(data)
  });
}

function setVisible(v){
  if(v) APP.classList.remove('hidden');
  else APP.classList.add('hidden');
}

function formatBigIntString(s) {
  s = String(s ?? '0').replace(/[^\d]/g, '');
  if (s === '') return '0';

  if (s.length <= 15) {
    const n = Number(s);
    if (Number.isFinite(n)) return n.toLocaleString();
    return s;
  }

  const units = [
    { name: 'K',  exp: 3 },
    { name: 'M',  exp: 6 },
    { name: 'B',  exp: 9 },
    { name: 'T',  exp: 12 },
    { name: 'Qa', exp: 15 },
    { name: 'Qi', exp: 18 },
    { name: 'Sx', exp: 21 },
    { name: 'Sp', exp: 24 },
    { name: 'Oc', exp: 27 },
    { name: 'No', exp: 30 },
    { name: 'Dc', exp: 33 },
  ];

  const len = s.length;
  let chosen = units[0];
  for (const u of units) {
    if (len - 1 >= u.exp) chosen = u;
  }

  const cut = len - chosen.exp;
  const head = s.slice(0, cut);
  const frac = s.slice(cut, cut + 2);
  return `${head}.${frac} ${chosen.name}`;
}

function computeStats(list){
  const total = list.length;
  const online = list.filter(p => p.online).length;
  const totalBank = list.reduce((a,p)=>a+(Number(p.sort_bank||0)),0);
  const totalCars = list.reduce((a,p)=>a+(Number(p.vehicles||0)),0);
  return { total, online, totalBank, totalCars };
}

function renderStats(list){
  const s = computeStats(list);
  STATS.innerHTML = `
    <div class="pill">Players: <b>${s.total}</b></div>
    <div class="pill">Online: <b>${s.online}</b></div>
    <div class="pill">Total bank: <b>${Math.floor(s.totalBank).toLocaleString()}</b></div>
    <div class="pill">Total vehicles: <b>${Math.floor(s.totalCars).toLocaleString()}</b></div>
  `;
}

function sortPlayers(list){
  const mode = sortEl.value;
  const copy = [...list];
  const cmpName = (a,b) => String(a.name||'').localeCompare(String(b.name||''));

  if(mode === 'online'){
    copy.sort((a,b) => (b.online === a.online) ? cmpName(a,b) : (b.online ? 1 : -1));
  } else if(mode === 'name'){
    copy.sort(cmpName);
  } else if(mode === 'bank'){
    copy.sort((a,b)=> (Number(b.sort_bank||0) - Number(a.sort_bank||0)));
  } else if(mode === 'cash'){
    copy.sort((a,b)=> (Number(b.sort_cash||0) - Number(a.sort_cash||0)));
  } else if(mode === 'inv_money'){
    copy.sort((a,b)=> (Number(b.sort_inv||0) - Number(a.sort_inv||0)));
  } else if(mode === 'vehicles'){
    copy.sort((a,b)=> (Number(b.vehicles||0) - Number(a.vehicles||0)));
  }

  return copy;
}

function filterPlayers(){
  const q = (searchEl.value || '').toLowerCase().trim();
  if(!q) return players;

  return players.filter(p => {
    const hay = `${p.name} ${p.identifier} ${p.job}`.toLowerCase();
    return hay.includes(q);
  });
}

function rowHtml(p){
  const badge = p.online
    ? `<span class="badge ok">ONLINE</span>`
    : `<span class="badge bad">OFFLINE</span>`;

  return `
    <div class="row" data-id="${p.identifier}">
      <div class="nameBlock">
        <div class="nameLine">
          ${badge}
          <div style="min-width:0; font-weight:900; white-space:nowrap; overflow:hidden; text-overflow:ellipsis;">
            ${escapeHtml(p.name)}
          </div>
        </div>
        <div class="small">${escapeHtml(p.job || 'unknown')} · <span class="mono">${escapeHtml(p.identifier)}</span></div>
      </div>

      <div class="kpis">
        <div class="kpi">
          <div class="label">Bank</div>
          <div class="val">${formatBigIntString(p.bank)}</div>
        </div>
        <div class="kpi">
          <div class="label">${cashFromOx ? 'Cash (ox)' : 'Cash'}</div>
          <div class="val">${formatBigIntString(p.cash)}</div>
        </div>
        <div class="kpi">
          <div class="label">Inv $</div>
          <div class="val">${formatBigIntString(p.inv_money)}</div>
        </div>
        <div class="kpi">
          <div class="label">Cars</div>
          <div class="val">${Number(p.vehicles||0).toLocaleString()}</div>
        </div>
      </div>
    </div>
  `;
}

function renderList(){
  const filtered = filterPlayers();
  const sorted = sortPlayers(filtered);
  renderStats(sorted);
  LIST.innerHTML = sorted.map(rowHtml).join('');
}

function renderDetails(p){
  if(!p){
    DETAILS.innerHTML = `<div class="muted">Select a player from the list.</div>`;
    return;
  }

  DETAILS.innerHTML = `
    <div style="font-weight:1000; font-size:16px;">${escapeHtml(p.name)}</div>
    <div class="mono" style="margin-top:4px;">${escapeHtml(p.identifier)}</div>
    <hr/>
    <div class="kv"><div class="k">Status</div><div class="v">${p.online ? 'ONLINE' : 'OFFLINE'}</div></div>
    <div class="kv"><div class="k">Job</div><div class="v">${escapeHtml(p.job || 'unknown')}</div></div>
    <div class="kv"><div class="k">Bank</div><div class="v">${formatBigIntString(p.bank)}</div></div>
    <div class="kv"><div class="k">${cashFromOx ? 'Cash (ox)' : 'Cash'}</div><div class="v">${formatBigIntString(p.cash)}</div></div>
    <div class="kv"><div class="k">Inv money (ox)</div><div class="v">${formatBigIntString(p.inv_money)}</div></div>
    <div class="kv"><div class="k">Black money</div><div class="v">${formatBigIntString(p.black_money)}</div></div>
    <div class="kv"><div class="k">Vehicles</div><div class="v">${Number(p.vehicles||0).toLocaleString()}</div></div>
    <hr/>
    <button class="btn ghost" id="copyIdBtn">Copy identifier</button>
  `;

  document.getElementById('copyIdBtn').addEventListener('click', () => {
    postNui('copyIdentifier', { text: p.identifier });
  });
}

function setHeader(){
  const who = me ? `${me.name} (${me.group})` : 'Admin';
  SUBTITLE.textContent = `Logged as ${who}`;
}

function setTimestamp(){
  if(!lastTs) return;
  const d = new Date(lastTs * 1000);
  TS.textContent = `Updated: ${d.toLocaleString()}`;
}

function readAmount(el){
  const n = Number(el.value || 0);
  if (!Number.isFinite(n) || n <= 0) return 0;
  return Math.floor(n);
}

window.addEventListener('message', (e) => {
  const msg = e.data;
  if(!msg || !msg.type) return;

  if(msg.type === 'setVisible'){
    setVisible(!!msg.visible);
  }

  if(msg.type === 'init'){
    token = msg.token || token;
    me = msg.me;
    players = msg.players || [];
    lastTs = msg.ts || null;

    cashFromOx = !!msg.cashFromOx;
    oxCashItem = msg.oxCashItem || 'money';
    oxHint.textContent = `ox cash item: "${oxCashItem}"`;

    selected = null;

    setHeader();
    setTimestamp();
    renderList();
    renderDetails(null);
  }

  if(msg.type === 'updatePlayers'){
    players = msg.players || [];
    lastTs = msg.ts || null;

    setTimestamp();
    renderList();

    if(selected){
      selected = players.find(x => x.identifier === selected.identifier) || null;
      renderDetails(selected);
    }
  }
});

LIST.addEventListener('click', (e) => {
  const row = e.target.closest('.row');
  if(!row) return;
  const id = row.getAttribute('data-id');
  selected = players.find(x => x.identifier === id) || null;
  renderDetails(selected);
});

closeBtn.addEventListener('click', () => postNui('close'));
refreshBtn.addEventListener('click', () => postNui('refresh'));

searchEl.addEventListener('input', renderList);
sortEl.addEventListener('change', renderList);

document.addEventListener('keydown', (e) => {
  if(e.key === 'Escape'){
    postNui('close');
  }
});

btnSet.addEventListener('click', () => {
  if(!selected) return;
  postNui('editMoney', {
    identifier: selected.identifier,
    account: moneyAccountEl.value,
    action: 'set',
    amount: readAmount(moneyAmountEl)
  });
});

btnAdd.addEventListener('click', () => {
  if(!selected) return;
  postNui('editMoney', {
    identifier: selected.identifier,
    account: moneyAccountEl.value,
    action: 'add',
    amount: readAmount(moneyAmountEl)
  });
});

btnRemove.addEventListener('click', () => {
  if(!selected) return;
  postNui('editMoney', {
    identifier: selected.identifier,
    account: moneyAccountEl.value,
    action: 'remove',
    amount: readAmount(moneyAmountEl)
  });
});

btnOxRemove.addEventListener('click', () => {
  if(!selected) return;
  postNui('removeOxCash', {
    identifier: selected.identifier,
    amount: readAmount(oxAmountEl)
  });
});
