"use strict";
const $ = id => document.getElementById(id);
const token = location.hash.slice(1);
history.replaceState(null, "", "/");
const pc = new RTCPeerConnection({iceServers: []});
const remote = new MediaStream();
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

function draw() {
  const ready = pc.connectionState === "connected" && !finished;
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
  if (["failed","disconnected","closed"].includes(pc.connectionState)) return fail();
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
    const {role,event,closed,ram} = await post("/poll");
    if (closed) return fail();
    $("role").textContent = role === "aio" ? "All-in-One" : "Laptop";
    $("ram").textContent = ram == null ? "" : "RAM de la AIO · " + ram + " %";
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
    setTimeout(poll, pc.connectionState === "connected" ? 650 : 220);
  } catch { fail(); }
}
setTimeout(() => {
  if (pc.connectionState !== "connected") end("Sin conexión multimedia. Revisa la red local, el aislamiento Wi-Fi y los permisos del navegador.");
}, 45000);
poll();
