const assert = require("node:assert/strict"),fs=require("node:fs"),vm=require("node:vm");
const code=fs.readFileSync(__dirname+"/../inicio.js","utf8");
const elements={},requests=[];
let next;
const context=vm.createContext({
  location:{hash:"#session",replace:u=>{next=u}},history:{replaceState(){}},AbortSignal,
  window:{addEventListener(){}},document:{getElementById:id=>elements[id]??={setAttribute(){},value:""}},
  setTimeout:()=>0,clearTimeout(){},
  fetch:async(path,opts)=>{
    assert.equal(opts.headers["X-Session"],"session");
    requests.push([path,JSON.parse(opts.body)]);
    return {ok:true,json:async()=>path==="/status"?{stage:"idle",ips:["10.8.0.2"]}:{stage:"connected"}};
  }
});
vm.runInContext(code,context);
setImmediate(()=>{
  assert.equal(elements.ips.textContent,"10.8.0.2");
  assert.equal(elements.start.disabled,false);
  elements.laptop.onclick();
  assert.equal(elements.fire.hidden,true);
  assert.equal(elements.keyRow.hidden,false);
  context.document.getElementById("peer").value="10.8.0.3";
  elements.pin.value="test";
  elements.form.onsubmit({preventDefault(){}});
  setImmediate(()=>{
    assert.equal(requests[1][1].role,"laptop");
    assert.equal(elements.pin.value,"");
    assert.equal(next,"/#session");
    console.log("OK · IP, rol, conexión y limpieza de la clave");
  });
});
