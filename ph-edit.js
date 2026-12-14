/* Editor para administración: ventana con campos, motivo y botones de quitar / eliminar. */
(function(){
"use strict";
if(window.PHE)return;
var EP=(window.PH_CONFIG&&PH_CONFIG.url)?PH_CONFIG.url+"/ph":"";
function key(){try{return localStorage.getItem("ph_key_dueno")||localStorage.getItem("ph_token")||""}catch(e){return ""}}
function rol(){try{return (JSON.parse(localStorage.getItem("ph_user")||"{}")||{}).rol||""}catch(e){return ""}}
function api(a,code,datos){
  return fetch(EP+"?action="+a+"&key="+encodeURIComponent(key())+(code?"&code="+encodeURIComponent(code):"")+(datos?"&datos="+encodeURIComponent(JSON.stringify(datos)):"")).then(function(r){return r.json()});
}
function el(t,txt,c){var e=document.createElement(t);if(txt!=null)e.textContent=txt;if(c)e.className=c;return e}
var css=document.createElement("style");
css.textContent=".phe{position:fixed;inset:0;z-index:80;background:rgba(0,0,0,.82);display:flex;align-items:flex-end;justify-content:center;padding:0}"
+"@media(min-width:640px){.phe{align-items:center;padding:18px}}"
+".phe-b{background:#121216;border:1px solid #24242B;border-radius:24px 24px 0 0;padding:20px;width:100%;max-width:440px;max-height:92vh;overflow:auto;color:#f4f4f5;font-family:Montserrat,system-ui,sans-serif}"
+"@media(min-width:640px){.phe-b{border-radius:24px}}"
+".phe-b h2{margin:0 0 4px;font-size:21px}.phe-b .s{color:#8C8C96;font-size:13px;margin-bottom:14px;line-height:1.45}"
+".phe-b label{display:block;font-size:12.5px;font-weight:700;color:#A9A9B3;margin:10px 0 5px}"
+".phe-b input,.phe-b select,.phe-b textarea{width:100%;box-sizing:border-box;background:#0b0b0e;border:1.5px solid #24242B;border-radius:12px;padding:12px 13px;color:#fff;font:600 15.5px Montserrat,sans-serif;margin:0;color-scheme:dark}"
+".phe-b input:focus,.phe-b select:focus,.phe-b textarea:focus{outline:0;border-color:var(--red,#CA0215)}"
+".phe-b .ck{display:flex;align-items:center;gap:10px;font-size:14px;font-weight:600;color:#E7E7EA;margin-top:12px}.phe-b .ck input{width:auto}"
+".phe-b button{border:0;border-radius:12px;padding:13px 16px;min-height:46px;font:700 14px Montserrat,sans-serif;text-transform:none;letter-spacing:0;cursor:pointer;background:var(--red,#CA0215);color:#fff}"
+".phe-b button.g{background:transparent;border:1.5px solid #24242B;color:#E7E7EA}"
+".phe-b button.d{background:transparent;border:1.5px solid #6b1620;color:#ff8e9a}"
+".phe-b button.dd{background:#b3202f}"
+".phe-r{display:grid;gap:8px;margin-top:16px}.phe-m{min-height:20px;margin-top:10px;font-size:13.5px;font-weight:600;color:#ffb3ba}"
+".phe-hr{height:1px;background:#24242B;margin:16px 0 4px}.phe-w{font-size:13px;line-height:1.5;color:#E7E7EA;background:#2a1013;border:1px solid #6b1620;border-radius:12px;padding:12px;margin-top:12px}";
document.head.appendChild(css);

function close(){var o=document.querySelector(".phe");if(o)o.remove()}

/* sheet({title, sub, fields:[{k,label,type,value,placeholder,opts,max}], save:fn(data)->Promise, saveLabel,
          extra:[{label,cls,run:fn}], del:{label,warn,privacy,run:fn(extraData)->Promise}, done:fn}) */
function sheet(o){
  close();
  var ov=el("div",null,"phe"),b=el("div",null,"phe-b");ov.appendChild(b);
  b.appendChild(el("h2",o.title));if(o.sub)b.appendChild(el("div",o.sub,"s"));
  var inputs={};
  (o.fields||[]).forEach(function(f){
    var inp;
    if(f.type==="check"){var w=el("label",null,"ck");inp=el("input");inp.type="checkbox";inp.checked=!!f.value;w.appendChild(inp);w.appendChild(document.createTextNode(f.label));b.appendChild(w);inputs[f.k]=inp;return}
    b.appendChild(el("label",f.label));
    if(f.type==="select"){inp=el("select");f.opts.forEach(function(p){var op=el("option",p[1]);op.value=p[0];inp.appendChild(op)});inp.value=f.value==null?"":f.value}
    else if(f.type==="area"){inp=el("textarea");inp.rows=3;inp.value=f.value||""}
    else{inp=el("input");inp.type=f.type||"text";inp.value=f.value==null?"":f.value;if(f.type==="tel")inp.inputMode="tel"}
    if(f.max)inp.maxLength=f.max;if(f.placeholder)inp.placeholder=f.placeholder;
    b.appendChild(inp);inputs[f.k]=inp;
  });
  var msg=el("div",null,"phe-m");
  var mot=null;
  if(o.save||o.del||(o.extra&&o.extra.length)){b.appendChild(el("label","Motivo del cambio (opcional)"));mot=el("input");mot.maxLength=120;mot.placeholder="Ej. se marcó por error";b.appendChild(mot)}
  b.appendChild(msg);
  var row=el("div",null,"phe-r");b.appendChild(row);
  function busy(x){[].forEach.call(b.querySelectorAll("button"),function(q){q.disabled=x})}
  function data(){var d={};Object.keys(inputs).forEach(function(k){var i=inputs[k];d[k]=i.type==="checkbox"?i.checked:i.value});return d}
  function motivo(){return mot?mot.value.trim():""}
  function run(fn,extra){
    busy(true);msg.textContent="";
    var d=extra||{};if(motivo())d.motivo=motivo();
    Promise.resolve(fn(d)).then(function(r){
      busy(false);
      if(r&&r.ok===false){msg.textContent=r.msg||"No se pudo";return}
      close();if(o.done)o.done(r);
    }).catch(function(){busy(false);msg.textContent="Sin conexión. Intenta de nuevo."});
  }
  if(o.save){var s=el("button",o.saveLabel||"Guardar cambios");s.onclick=function(){run(function(d){var x=data();Object.keys(d).forEach(function(k){x[k]=d[k]});return o.save(x)})};row.appendChild(s)}
  (o.extra||[]).forEach(function(x){var q=el("button",x.label,x.cls||"g");q.onclick=function(){
    if(x.confirm&&!window.confirm(x.confirm))return;run(x.run)};row.appendChild(q)});
  if(o.del){
    var q=el("button",o.del.label||"Eliminar","d");
    q.onclick=function(){
      row.textContent="";b.insertBefore(el("div",null,"phe-hr"),msg);
      var w=el("div",o.del.warn||"Se elimina del panel. Esta acción no se puede deshacer desde aquí.","phe-w");b.insertBefore(w,msg);
      var pv=null;if(o.del.privacy){var l=el("label",null,"ck");pv=el("input");pv.type="checkbox";l.appendChild(pv);l.appendChild(document.createTextNode("El titular pidió que se borren sus datos"));b.insertBefore(l,msg)}
      var yes=el("button","Sí, eliminar","dd"),no=el("button","Cancelar","g");
      yes.onclick=function(){run(o.del.run,pv&&pv.checked?{privado:"1"}:{})};no.onclick=function(){sheet(o)};
      row.appendChild(yes);row.appendChild(no);
    };row.appendChild(q);
  }
  var c=el("button","Cerrar","g");c.onclick=close;row.appendChild(c);
  ov.onclick=function(e){if(e.target===ov)close()};
  document.body.appendChild(ov);
  var first=b.querySelector("input,select,textarea");if(first&&window.innerWidth>640)first.focus();
}

var ESTADOS=[["solicitud","Solicitud por confirmar"],["reservada","En espera"],["llego","Llegó"],["no_llego","No llegó"],["cancelada","Cancelada"]];

/* Datos de la persona (todas sus visitas). r = respuesta de api("cliente") */
function cliente(ck,r,done){
  sheet({title:"Editar cliente",sub:"Los cambios aplican a todas sus visitas y reservas.",
    fields:[{k:"nombre",label:"Nombre",value:r.nombre,max:80},{k:"wa",label:"WhatsApp",type:"tel",value:r.wa,max:20},
      {k:"nacimiento",label:"Fecha de nacimiento",type:"date",value:(r.nacimiento||"").slice(0,10)},{k:"instagram",label:"Instagram",value:r.instagram,max:40},
      {k:"etiqueta",label:"Etiqueta",value:r.etiqueta,max:30},{k:"nota",label:"Nota interna",type:"area",value:r.nota,max:300},
      {k:"promos",label:"Acepta promociones",type:"check",value:r.promos}],
    save:function(d){return api("cliente_editar",ck,d)},done:done,
    del:{label:"Eliminar cliente",privacy:true,warn:"Se eliminan todos sus registros y su ficha. Sus reservas se conservan sin su vínculo. No se puede deshacer desde el panel.",run:function(d){return api("cliente_eliminar",ck,d)}}});
}
/* Una visita (registro). x = {codigo, noche, rp, estado, nombre} */
function registro(x,done){
  var ex=[];
  if(x.estado==="entró")ex.push({label:"Quitar entrada (conserva sus datos)",cls:"g",run:function(d){return api("registro_quitar",x.codigo,d)}});
  sheet({title:x.nombre||"Visita",sub:(x.estado==="entró"?"Ya entró. ":"Aún no entra. ")+"Código "+x.codigo+".",
    fields:[{k:"noche",label:"Noche",type:"date",value:(x.noche||"").slice(0,10)},{k:"rp",label:"RP que lo registró",value:x.rp||"",max:30,placeholder:"Sin RP"}],
    save:function(d){return api("registro_editar",x.codigo,{noche:d.noche,rp:d.rp,motivo:d.motivo})},extra:ex,done:done,
    del:{label:"Eliminar registro (entrada e información)",warn:"Se elimina este registro con su entrada y su información. Los demás registros de la persona se quedan.",run:function(d){return api("registro_eliminar",x.codigo,d)}}});
}
/* Una reserva. x = fila de api("reservas"); delOk = solo admin puede eliminar */
function reserva(x,done){
  var adm=rol()==="admin";
  sheet({title:"Editar reserva",sub:"Ticket "+(x.ticket||""),
    fields:[{k:"titular",label:"Titular",value:x.titular,max:80},{k:"telefono",label:"Teléfono del titular",type:"tel",value:x.telefono,max:20},
      {k:"mesa",label:"Mesa",type:"number",value:x.mesa==null?"":x.mesa},{k:"personas",label:"Personas",type:"number",value:x.personas},
      {k:"hora",label:"Hora",value:x.hora,max:20},{k:"consumo",label:"Consumo",value:x.consumo,max:120},{k:"rp",label:"RP",value:x.rp,max:30},
      {k:"nota",label:"Nota",type:"area",value:x.nota,max:300},
      {k:"estado",label:"Estado",type:"select",opts:ESTADOS,value:x.estado},{k:"noche",label:"Noche",type:"date",value:(x.noche||"").slice(0,10)}],
    save:function(d){d.id=x.id;return api("reserva_editar",null,d)},done:done,
    del:adm?{label:"Eliminar reserva",warn:"Se elimina la reserva. Si solo quieres avisar que no llegó, mejor cámbiale el estado.",run:function(d){d.id=x.id;return api("reserva_eliminar",null,d)}}:null});
}
function user(){try{return JSON.parse(localStorage.getItem("ph_user")||"{}")||{}}catch(x){return {}}}
window.PHE={api:api,rol:rol,user:user,sheet:sheet,cliente:cliente,registro:registro,reserva:reserva,close:close,isAdmin:function(){return rol()==="admin"}};
})();
