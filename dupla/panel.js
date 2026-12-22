"use strict";
const $ = id => document.getElementById(id);
const token = location.hash.slice(1);
history.replaceState(null, "", "/");
let pc;
try { pc = new RTCPeerConnection({iceServers: []}); }
catch { pc = {connectionState:"failed", close(){}}; }
const remote = typeof MediaStream === "function" ? new MediaStream() : null;
$("remote").srcObject = remote;
let video = null, mic = null, source = "off", generation = 0;
let finished = false, started = false, pending = false;
let other = {video: "off", mic: false};
const labels = {off:"", screen:"Pantalla", camera:"Cámara"};

async function post(url, data) {
  const response = await fetch(url, {method:"POST", headers:{"X-Session":token},
    body: JSON.stringify(data || {}), keepalive: url === "/end",
    signal: AbortSignal.timeout(5000)});
  if (!response.ok) throw Error("Panel caducado");
  return response.json();
}
const send = data => post("/signal", data);

let controlOn=false,changing=false;
function paintControl(c, role) {
  if (!c || finished) return;
  $("drive").hidden=false;
  $("energy").hidden=false;
  controlOn=c.enabled;
  $("drive").setAttribute("data-live",c.busy?"yes":"no");
  $("driveAction").textContent=c.enabled?"Pausar control":role==="aio"?"Permitir control":"Activar borde";
  $("driveAction").setAttribute("aria-pressed",String(c.enabled));
  $("driveAction").disabled=changing;
  $("quickRow").hidden=role!=="aio";
  $("quick").disabled=c.enabled;
  $("driving").textContent=c.busy?(role==="aio"?"La laptop controla este equipo":"Controlando la AIO · F12 para volver"):c.note;
  $("driveHint").textContent=role==="aio"?"Autoriza solo tu laptop. Podrá usar el mouse y el teclado de este escritorio.":"Cierra Lan Mouse en ambos equipos. Cruza el borde violeta y regresa por el mismo lado o pulsa F12.";
}
$("driveAction").onclick=async()=>{
  if(changing || finished)return;
  changing=true;
  $("driveAction").disabled=true;
  try{
    const state=await post("/control",{enabled:!controlOn,quick:$("quick").checked});
    changing=false;
    paintControl(state,$("role").textContent==="Laptop"?"laptop":"aio");
  }catch{fail();}
};

$("energy").onclick = () => post("/energy").catch(()=>{
  $("notice").textContent="Abre Ajustes → Energía en este equipo.";
});
const edges = ["top","left","right","bottom"];
let moving = false, switching = false, sharing = false;
function clipState(c) {
  if (!c || finished) return;
  sharing = c.enabled;
  $("share").disabled = switching;
  $("share").setAttribute("aria-pressed", String(c.enabled));
  $("share").textContent = c.enabled ? "Pausar" : "Compartir";
  $("sharing").textContent = (c.active ? "Activo · " : "") + c.note +
      (c.peer && !c.enabled ? " · El otro equipo está listo" : "");
}
$("share").onclick = async () => {
  if (finished || switching) return;
  switching = true;
  $("share").disabled = true;
  try {
    const data = await post("/clipboard", {enabled:!sharing});
    switching = false;
    clipState(data);
  } catch { fail(); }
};
async function move(side) {
  if (finished || moving) return;
  moving = true;
  for (const key of edges) $(key).disabled = true;
  $("where").textContent = "Consultando el borde…";
  try {
    const data = await post("/position", {side});
    if (finished) return;
    if (data.side) for (const key of edges) $(key).setAttribute("aria-pressed", String(data.side === key));
    $("where").textContent = data.note;
  } catch { $("where").textContent = "Vuelve a elegir el borde."; }
  finally {
    moving = false;
    for (const key of edges) $(key).disabled = finished;
  }
}
for (const key of edges) $(key).onclick = () => move(key);
let mediaDown = false;
function stopMedia() {
  if (finished || mediaDown) return;
  mediaDown = true;
  release();
  pc.close();
  $("remote").srcObject = null;
  $("status").textContent = "Sin audio ni vídeo";
  $("hint").textContent = "Puedes seguir usando el portapapeles y el control. Para recuperar el vídeo, inicia otra sesión.";
  $("notice").textContent = "Revisa los permisos de red del navegador.";
  draw();
}

function draw() {
  const ready = pc.connectionState === "connected" && !finished && !mediaDown;
  const picture = ready && other.video !== "off";
  $("idle").hidden = picture;
  $("remote").style.visibility = picture ? "visible" : "hidden";
  $("incoming").textContent = ready ? [labels[other.video], other.mic ? "Audio disponible" : ""].filter(Boolean).join(" · ") : "";
  $("listen").disabled = !ready || !other.mic;
  if (!other.mic) $("remote").muted = true;
  $("listen").textContent = $("remote").muted ? "Escuchar" : "Silenciar";
  $("full").disabled = !picture;
  $("local").textContent = [labels[source], mic ? "Micrófono" : ""].filter(Boolean).join(" · ") || "Sin compartir";
  for (const key of ["screen","camera","mic"]) {
    const live = key === "mic" ? !!mic : key === source;
    $(key).setAttribute("aria-pressed", String(live));
    $(key).disabled = pending || !ready;
  }
  $("stop").disabled = !(video || mic || pending);
  $("exit").disabled = finished;
  if (ready) {
    $("status").textContent = "Equipos conectados";
    $("hint").textContent = "Comparte una ventana desde el otro equipo para verla aquí.";
  }
}
function release() {
  generation++;
  for (const track of [video,mic]) if (track) track.stop();
  video = mic = null;
  source = "off";
  $("preview").srcObject = null;
  $("preview").hidden = true;
}
function end(reason) {
  if (finished) return;
  finished = true;
  for (const key of [...edges, "share", "driveAction", "energy"]) $(key).disabled = true;
  $("driving").textContent = "Control desconectado";
  $("driveAction").textContent = "Desconectado";
  $("sharing").textContent = "Desconectado";
  $("share").setAttribute("aria-pressed", "false");
  $("share").textContent = "Compartir";
  release();
  pc.close();
  $("remote").srcObject = null;
  $("status").textContent = "Sesión cerrada";
  $("hint").textContent = reason;
  $("notice").textContent = "Pantalla, cámara y micrófono desactivados. Para volver a conectar, inicia otra sesión.";
  if (document.fullscreenElement) document.exitFullscreen().catch(()=>{});
  draw();
  post("/end").catch(()=>{});
}
const fail = () => end("Se perdió la conexión o caducó el panel.");
const sender = kind => pc.getTransceivers().find(t => t.receiver.track.kind === kind).sender;
function announce() {
  draw();
  if (!finished) send({type:"media", video:source, mic:!!mic}).catch(fail);
}
function off(kind) {
  const track = kind === "audio" ? mic : video;
  if (!track) return;
  track.stop();
  if (kind === "audio") mic = null;
  else {
    video = null; source = "off";
    $("preview").srcObject = null; $("preview").hidden = true;
  }
  if (!finished) sender(kind).replaceTrack(null).catch(fail);
  announce();
}
async function capture(key) {
  const audio = key === "mic";
  const kind = audio ? "audio" : "video";
  if (pending || finished || pc.connectionState !== "connected") return;
  if (audio ? mic : source === key) return off(kind);
  pending = true;
  const epoch = ++generation;
  draw();
  let track;
  try {
    const media = navigator.mediaDevices;
    const stream = await (key === "screen"
      ? media.getDisplayMedia({video:{frameRate:{ideal:24,max:30}}, audio:false})
      : media.getUserMedia(audio ? {audio:{echoCancellation:true},video:false} :
        {video:{width:{ideal:1280},height:{ideal:720},frameRate:{ideal:24}},audio:false}));
    track = stream.getTracks()[0];
    if (finished || epoch !== generation) return track.stop();
    await sender(kind).replaceTrack(track);
    if (finished || epoch !== generation) {
      track.stop();
      if (!finished) await sender(kind).replaceTrack(null);
      return;
    }
    if (audio) mic = track;
    else {
      if (video) video.stop();
      video = track; source = key;
      $("preview").srcObject = stream; $("preview").hidden = false;
    }
    track.onended = () => { if (track === video || track === mic) off(kind); };
    $("notice").textContent = "Compartiendo en directo. Pulsa el botón activo para apagar esa fuente.";
    announce();
  } catch(e) {
    if (track) track.stop();
    $("notice").textContent = "No se pudo activar esa fuente. Revisa permisos, dispositivo y portal de Niri. " + e.name;
  } finally { pending = false; draw(); }
}
for (const key of ["screen","camera","mic"]) $(key).onclick = () => capture(key);
$("stop").onclick = () => { generation++; off("video"); off("audio"); $("notice").textContent = "Envío local detenido."; };
$("exit").onclick = () => end("Desconectado desde este equipo.");
$("listen").onclick = async () => {
  $("remote").muted = !$("remote").muted;
  try { await $("remote").play(); } catch { $("remote").muted = true; }
  draw();
};
$("full").onclick = () => $("remote").requestFullscreen();
window.addEventListener("pagehide", () => end("Se cerró el panel."));
pc.ontrack = event => {
  remote.addTrack(event.track);
  $("remote").play().catch(()=>{});
};
pc.onconnectionstatechange = () => {
  if (["failed","disconnected","closed"].includes(pc.connectionState)) return stopMedia();
  draw();
};

async function describe(desc) {
  await pc.setLocalDescription(desc);
  // Enviar una sola descripción completa por el canal autenticado.
  if (pc.iceGatheringState !== "complete") await new Promise(resolve => {
    const timer = setTimeout(resolve, 6000);
    pc.onicegatheringstatechange = () => {
      if (pc.iceGatheringState === "complete") {clearTimeout(timer); resolve();}
    };
  });
  await send(pc.localDescription.toJSON());
}
async function poll() {
  if (finished) return;
  try {
    const {role,event,closed,ram,clip,control} = await post("/poll");
    if (finished) return;
    if (!switching) clipState(clip);
    if (control === null) $("edgeHint").textContent = "Borde de Lan Mouse para esta sesión.";
    if (!changing) paintControl(control,role);
    if (closed) return fail();
    $("role").textContent = role === "aio" ? "All-in-One" : "Laptop";
    $("ram").textContent = ram == null ? "" : "RAM de la AIO · " + ram + " %";
    if (!started && role === "laptop") {
      $("layout").hidden = false;
      move();
    }
    try {
      if (pc.connectionState === "failed") {started=true; stopMedia();}
      if (!mediaDown) {
        if (!started) {
          started = true;
          if (role === "laptop") {
            for (const kind of ["video","audio"]) pc.addTransceiver(kind, {direction:"sendrecv"});
            await describe(await pc.createOffer());
          }
        }
        if (event?.type === "media") {
          other = event; draw();
          if (other.video === "off" && document.fullscreenElement) document.exitFullscreen().catch(()=>{});
        } else if (event) {
          await pc.setRemoteDescription(event);
          if (event.type === "offer") {
            for (const t of pc.getTransceivers()) t.direction = "sendrecv";
            await describe(await pc.createAnswer());
          }
        }
      }
    } catch { stopMedia(); }
    setTimeout(poll, mediaDown || pc.connectionState === "connected" ? 650 : 220);
  } catch { fail(); }
}
setTimeout(() => {
  if (pc.connectionState !== "connected") stopMedia();
}, 45000);
poll();
