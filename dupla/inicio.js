"use strict";
const $ = id => document.getElementById(id);
const token = location.hash.slice(1);
history.replaceState(null,"","/inicio");
let role = "aio", done = false, busy = false, timer;
function select(value) {
  role = value;
  const aio = role === "aio";
  $("aio").setAttribute("aria-pressed",String(aio));
  $("laptop").setAttribute("aria-pressed",String(!aio));
  $("peerLabel").textContent = aio ? "IP de la laptop" : "IP de la AIO";
  $("fire").hidden = !aio;
  $("keyRow").hidden = aio;
  $("pin").required = !aio;
  $("start").textContent = aio ? "Crear invitación" : "Conectar";
}
$("aio").onclick = () => select("aio");
$("laptop").onclick = () => select("laptop");
async function post(path,body={}) {
  const r = await fetch(path,{method:"POST",headers:{"X-Session":token},
    body:JSON.stringify(body),keepalive:path==="/cancel",signal:AbortSignal.timeout(4000)});
  if (!r.ok) throw Error();
  return r.json();
}
async function update(path="/status",body) {
  if (done || busy) return;
  busy=true;
  clearTimeout(timer);
  $("start").disabled=true;
  try {
    const info=await post(path,body);
    if (done) return;
    if (info.stage==="connected") {
      done=true;
      $("pin").value="";
      $("code").textContent="";
      location.replace("/#"+token);
      return;
    }
    if (info.ips) $("ips").textContent=info.ips.join("  ·  ") || "Sin red física";
    const wait=["waiting","busy"].includes(info.stage);
    $("form").hidden=wait;
    $("cancel").hidden=!wait;
    $("code").hidden=!info.pin;
    $("code").textContent=info.pin||"";
    $("note").textContent=info.note||"";
    $("start").disabled=wait;
    if (wait) $("pin").value="";
    timer=setTimeout(()=>update(),wait?500:15000);
  } catch {
    $("code").hidden=true;
    $("note").textContent="Vuelve a abrir Dupla desde el menú.";
  } finally {busy=false;}
}
$("form").onsubmit=e=>{
  e.preventDefault();
  update("/begin",{role,peer:$("peer").value,pin:$("pin").value,permit:$("permit").checked});
};
function cancel(){
  if(done)return;
  done=true;
  post("/cancel").catch(()=>{});
  $("code").textContent="";
  $("cancel").hidden=true;
  $("note").textContent="Sesión cerrada. Ya puedes cerrar esta pestaña.";
}
$("cancel").onclick=cancel;
window.addEventListener("pagehide",cancel);
update();
