// Pruebas de la interfaz con dobles de WebRTC. Ejecutar con node tests/panel.cjs.
const vm = require("node:vm"), assert = require("node:assert/strict"), fs = require("node:fs");
const code = fs.readFileSync(__dirname + "/../panel.js", "utf8");
const elements = {}, transceivers = [], tracks = [], sent = [];
let inputs = 0, late, manual = false;
function fake(kind) {
  ++inputs;
  const track = {kind,enabled:true,stop(){this.enabled=false}};
  tracks.push(track);
  const stream = {getTracks:()=>[track]};
  if (manual) return new Promise(resolve=>{late=()=>resolve(stream)});
  return Promise.resolve(stream);
}
const context = vm.createContext({
  window:{addEventListener(){}}, document:{getElementById(id) {
    return elements[id] ??= {setAttribute(k,v){this[k]=v},style:{},muted:true,play:async()=>{}};
  }},
  navigator:{mediaDevices:{
    getDisplayMedia:opts=>{assert.equal(opts.audio,false);return fake("video")},
    getUserMedia:opts=>fake(opts.audio?"audio":"video")
  }},
  location:{hash:"#test"},history:{replaceState(){}},AbortSignal,
  setTimeout:()=>0,MediaStream:class {},
  RTCPeerConnection:class {
    constructor(){this.connectionState="connected";this.iceGatheringState="complete"}
    addTransceiver(kind){transceivers.push({receiver:{track:{kind}},sender:{async replaceTrack(t){this.track=t}}})}
    getTransceivers(){return transceivers}
    createOffer(){return {toJSON(){return {type:"offer",sdp:"example"}}}}
    async setLocalDescription(desc){this.localDescription=desc}
    close(){this.connectionState="closed"}
  },
  fetch:async(url,opts)=>{
    assert.equal(opts.headers["X-Session"],"test");
    if(url==="/control")return {ok:true,json:async()=>({enabled:JSON.parse(opts.body).enabled, note:"ok"})};
    if(url==="/position")return {ok:true,json:async()=>({side:JSON.parse(opts.body).side||"left",note:"ok"})};
    if(url==="/clipboard")return {ok:true,json:async()=>({enabled:JSON.parse(opts.body).enabled,note:"ok"})};
    if(url==="/signal")sent.push(JSON.parse(opts.body));
    return {ok:true,json:async()=>({role:"laptop",ram:33,control:{enabled:false,note:"ok"},clip:{enabled:false,note:"ok"}})};
  }
});
vm.runInContext(code,context);
setImmediate(async()=>{
  try{
    vm.runInContext("draw()",context);
    assert.equal(elements.left["aria-pressed"],"true");
    await elements.right.onclick();
    assert.equal(elements.right["aria-pressed"],"true");
    assert.equal(elements.left["aria-pressed"],"false");
    await elements.share.onclick();
    assert.equal(elements.share.textContent,"Pausar");
    await elements.share.onclick();
    assert.equal(elements.share.textContent,"Compartir");
    assert.equal(elements.drive.hidden,false);
    assert.equal(elements.driveAction.textContent,"Activar borde");
    await elements.driveAction.onclick();
    assert.equal(elements.driveAction.textContent,"Pausar control");
    await elements.driveAction.onclick();
    assert.equal(elements.driveAction.textContent,"Activar borde");
    assert.equal(inputs,0);
    assert.equal(sent[0].type,"offer");
    await elements.screen.onclick();
    assert.equal(sent.at(-1).video,"screen");
    assert.equal(sent.at(-1).mic,false);
    await elements.camera.onclick();
    assert.equal(tracks[0].enabled,false);
    await elements.mic.onclick();
    assert.equal(sent.at(-1).mic,true);
    elements.stop.onclick();
    assert(tracks.every(t=>!t.enabled));
    manual=true;
    const request=elements.camera.onclick();
    elements.stop.onclick();
    late();await request;
    assert(tracks.every(t=>!t.enabled));
    manual=false;
    await elements.mic.onclick();
    vm.runInContext("stopMedia()",context);
    assert.equal(elements.share.disabled,false);
    elements.exit.onclick();
    assert.equal(elements.share.disabled,true);
    assert(tracks.every(t=>!t.enabled));
    assert.equal(elements.mic.disabled,true);
    console.log("OK · inicio, pantalla, cámara, micrófono, parada, permiso tardío y cierre");
  }catch(e){console.error(e);process.exitCode=1}
});
