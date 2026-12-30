/// The phone/tablet control page served at http://<this Mac>:<port>/. Self-contained: no internet needed.
enum WebPanel {
    static let html = #"""
<!DOCTYPE html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="apple-mobile-web-app-capable" content="yes"><title>Vista remote</title>
<style>
:root{color-scheme:dark;--bg:#0e1014;--card:#171a21;--line:#262b35;--text:#e8eaef;--dim:#8c93a3;--accent:#4fb37a;--warn:#d9534f}
*{box-sizing:border-box}body{margin:0;font:15px/1.35 -apple-system,system-ui,sans-serif;background:var(--bg);color:var(--text);padding:12px;padding-bottom:40px}
h2{font-size:12px;letter-spacing:.08em;text-transform:uppercase;color:var(--dim);margin:18px 0 8px}
.card{background:var(--card);border:1px solid var(--line);border-radius:12px;padding:12px}
.row{display:flex;gap:8px;align-items:center}.grow{flex:1}
button{font:inherit;color:var(--text);background:#232833;border:1px solid var(--line);border-radius:10px;padding:12px 10px;min-height:46px;cursor:pointer}
button:active{transform:scale(.98)}button.on{background:var(--warn);border-color:var(--warn)}
#go{background:var(--accent);border-color:var(--accent);color:#04140a;font-weight:700;font-size:22px;min-height:72px}
#preview{width:100%;aspect-ratio:16/9;border-radius:10px;background:#000;display:block;object-fit:cover}
.status{color:var(--dim);font-size:13px;margin-top:6px}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(140px,1fr));gap:8px}
.cue{display:flex;gap:10px;align-items:center;text-align:left;width:100%;margin-bottom:6px}
.cue .n{width:26px;color:var(--dim)}.cue.current{border-color:var(--accent);background:#1c2a22}
.cue small{display:block;color:var(--dim);font-size:12px}
label{display:block;margin:10px 0 2px;font-size:13px;color:var(--dim)}
input[type=range]{width:100%;accent-color:var(--accent)}
.val{float:right;color:var(--text)}
#err{display:none;background:var(--warn);color:#fff;padding:8px 10px;border-radius:8px;margin-bottom:8px}
</style></head><body>
<div id="err">Can't reach Vista. Is it running, and is this device on the same network?</div>
<img id="preview" alt="">
<div class="status" id="status">Connecting…</div>

<div class="row" style="margin-top:10px">
  <button class="grow" onclick="send('/vista/back')">◀ Back</button>
  <button id="go" class="grow" style="flex:2" onclick="send('/vista/go')">GO</button>
</div>
<div class="status" id="next"></div>

<div class="row" style="margin-top:10px">
  <button id="blackout" class="grow" onclick="send('/vista/blackout')">Blackout</button>
  <button id="freeze" class="grow" onclick="send('/vista/freeze')">Freeze</button>
</div>

<h2>Seasons</h2>
<div class="grid" style="grid-template-columns:repeat(4,1fr)">
  <button onclick="season(0)">Spring</button><button onclick="season(1)">Summer</button>
  <button onclick="season(2)">Autumn</button><button onclick="season(3)">Winter</button>
</div>
<label>Season change time <span class="val" id="stv">20 s</span></label>
<input type="range" id="st" min="0" max="60" step="1" value="20" oninput="stv.textContent=this.value+' s'">

<h2>Cues</h2><div id="cues"></div>
<h2>Presets</h2><div class="grid" id="presets"></div>

<h2>Live</h2>
<div class="card">
  <label>Audio reactivity <span class="val" id="rv"></span></label>
  <input type="range" id="react" min="0" max="1" step="0.01" oninput="rv.textContent=Math.round(this.value*100)+'%'" onchange="send('/vista/reactivity',[],[+this.value])">
  <div id="params"></div>
</div>

<script>
let state=null, dragging=false;
const $=id=>document.getElementById(id);
async function send(address,args=[],numbers=[]){
  try{const r=await fetch('/api/command',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({address,args,numbers})});
      if(r.ok){render(await r.json());}}catch(e){$('err').style.display='block';}
}
function season(s){send('/vista/param/season',[],[s,+$('st').value]);}
function esc(s){return String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));}
function render(s){
  state=s;$('err').style.display='none';
  $('status').textContent=(s.preset?s.preset:s.engine)+(s.transitioning?' · changing…':'')+' · '+s.show;
  $('next').textContent=s.nextCue?('Next: '+s.nextCue):(s.cues.length?'End of cue list':'No cues yet');
  $('blackout').classList.toggle('on',s.blackout);$('freeze').classList.toggle('on',s.frozen);
  if(!dragging){$('react').value=s.reactivity;$('rv').textContent=Math.round(s.reactivity*100)+'%';}
  $('cues').innerHTML=s.cues.map(c=>`<button class="cue ${c.number===s.position?'current':''}" onclick="send('/vista/cue',[],[${c.number}])"><span class="n">${c.number}</span><span>${esc(c.name)}<small>${esc(c.summary)}</small></span></button>`).join('');
  const pk=s.presets.map(p=>p.id).join();
  if($('presets').dataset.k!==pk){$('presets').dataset.k=pk;
    $('presets').innerHTML=s.presets.map(p=>`<button onclick="send('/vista/preset',[${JSON.stringify(p.id).replace(/"/g,'&quot;')}])">${esc(p.name)}<br><small style="color:var(--dim)">${esc(p.engine)}</small></button>`).join('');}
  if(!dragging){
    const keys=s.params.map(p=>p.key).join();
    if($('params').dataset.k!==keys){$('params').dataset.k=keys;
      $('params').innerHTML=s.params.map(p=>`<label>${esc(p.label)} <span class="val" id="v_${p.key}"></span></label><input type="range" id="p_${p.key}" min="${p.min}" max="${p.max}" step="0.01" onpointerdown="dragging=true" onpointerup="dragging=false" oninput="send('/vista/param/${p.key}',[],[+this.value])">`).join('');}
    for(const p of s.params){$('p_'+p.key).value=p.value;$('v_'+p.key).textContent=p.display;}
  }
}
async function poll(){try{const r=await fetch('/api/state');render(await r.json());}catch(e){$('err').style.display='block';}setTimeout(poll,700);}
function pic(){const i=new Image();i.onload=()=>{$('preview').src=i.src;setTimeout(pic,1000)};i.onerror=()=>setTimeout(pic,2000);i.src='/preview.jpg?'+Date.now();}
document.addEventListener('pointerup',()=>dragging=false);
poll();pic();
</script></body></html>
"""#
}
