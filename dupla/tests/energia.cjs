// Ejecuta la lógica de ajustes sin depender de una sesión de Quickshell.
const assert = require("node:assert/strict"), fs = require("node:fs"), vm = require("node:vm");
const dir = __dirname + "/../../home/.config/quickshell/";
const catalog = fs.readFileSync(dir+"ajustes/Catalogo.qml", "utf8");
const qml = fs.readFileSync(dir+"bloqueo/shell.qml", "utf8");
const options = vm.runInNewContext(catalog.split("readonly property var opciones:")[1].trim().slice(0,-1));
const mode = options.find(o=>o.id==="energia.modoPantalla");
assert.equal(mode.def, "bloqueo");
assert.equal(mode.lista.map(o=>o.v).join(","), "bloqueo,inactividad,nunca");
const code = qml.slice(qml.indexOf("function opc("),qml.indexOf("function aplicarAjustes("));
const root = {conf:{},bloqueado:false,reiniciandoMonitores:false};
const env = vm.createContext({root});
vm.runInContext(code+"\nroot.opc = opc; tiemposDeAjustes()",env);
function enabled(id) {
  const expr = qml.split("id: "+id+"\n")[1].match(/enabled: (.*)/)[1];
  return vm.runInContext(expr,env);
}
assert.equal(root.apagarPantallaSeg, 30);
assert.equal(enabled("inactivoPantalla"), false);
root.bloqueado = true;
assert.equal(enabled("inactivoPantalla"), true);
for (const [min,sec] of [[1,60],[11,660],[300,14400],["bad",900]]) {
  root.conf = {"energia.modoPantalla":"inactividad","energia.pantallaMin":min};
  env.tiemposDeAjustes();
  assert.equal(root.inactividadPantallaSeg, sec);
  assert.equal(enabled("pantallaPorTiempo"), true);
  assert.equal(enabled("inactivoPantalla"), false);
}
root.conf = {"energia.modoPantalla":"nunca"};
env.tiemposDeAjustes();
for (const locked of [true,false]) {
  root.bloqueado = locked;
  assert.equal(enabled("inactivoPantalla") || enabled("pantallaPorTiempo"), false);
  assert.equal(enabled("inactivoBloquear"), !locked);
}
assert.equal(root.suspenderSeg,1800);
console.log("OK · modos de pantalla, límites, bloqueo y suspensión independientes");
