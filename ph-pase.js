/* Pase con QR del cliente: lo muestra, lo convierte en imagen y lo manda por WhatsApp. Requiere ph-qr.js y ph-edit.js. */
(function(){
"use strict";
if(window.PHP)return;
function el(t,txt,c){var e=document.createElement(t);if(txt!=null)e.textContent=txt;if(c)e.className=c;return e}
function fmtNoche(s){var m=/^(\d{4})-(\d\d)-(\d\d)/.exec(s||"");if(!m)return "";var d=new Date(+m[1],+m[2]-1,+m[3]);
  return d.toLocaleDateString("es-MX",{weekday:"long",day:"numeric",month:"long"})}
function club(){return (window.CLUB&&CLUB.nombre)||"Penthouse"}
function logoImg(){return new Promise(function(ok){var i=new Image();i.onload=function(){ok(i)};i.onerror=function(){ok(null)};i.src="logo.png"})}

/* Dibuja el pase (1080x1350) y devuelve un canvas */
function dibujar(p){
  return logoImg().then(function(logo){
    var W=1080,H=1450,c=document.createElement("canvas");c.width=W;c.height=H;var x=c.getContext("2d");
    var red=getComputedStyle(document.documentElement).getPropertyValue("--red").trim()||"#CA0215";
    x.fillStyle="#08080A";x.fillRect(0,0,W,H);
    var g=x.createRadialGradient(W/2,0,50,W/2,0,900);g.addColorStop(0,red+"66");g.addColorStop(1,"#08080A00");x.fillStyle=g;x.fillRect(0,0,W,H);
    if(logo){var lw=520,lh=lw*logo.height/logo.width;x.drawImage(logo,(W-lw)/2,80,lw,lh)}
    else{x.fillStyle="#fff";x.font="700 90px Montserrat,sans-serif";x.textAlign="center";x.fillText(club().toUpperCase(),W/2,170)}
    x.textAlign="center";x.fillStyle="#fff";
    x.font="700 78px Montserrat,system-ui,sans-serif";
    var nm=p.nombre||"";while(x.measureText(nm).width>W-160&&nm.length>6)nm=nm.slice(0,-2);if(nm!==(p.nombre||""))nm=nm.trim()+"…";
    x.fillText(nm,W/2,360);
    x.fillStyle="#A9A9B3";x.font="600 38px Montserrat,system-ui,sans-serif";
    var fe=fmtNoche(p.noche);if(fe)x.fillText(fe.charAt(0).toUpperCase()+fe.slice(1),W/2,425);
    // QR
    var q=qrcode(0,"M");q.addData("PH:"+p.codigo);q.make();var n=q.getModuleCount(),box=520,cell=Math.floor(box/n),side=cell*n,pad=36;
    var qx=(W-side)/2,qy=480;
    x.fillStyle="#fff";x.beginPath();if(x.roundRect)x.roundRect(qx-pad,qy-pad,side+pad*2,side+pad*2,36);else x.rect(qx-pad,qy-pad,side+pad*2,side+pad*2);x.fill();
    x.fillStyle="#000";for(var r=0;r<n;r++)for(var k=0;k<n;k++)if(q.isDark(r,k))x.fillRect(qx+k*cell,qy+r*cell,cell,cell);
    var by=qy+side+pad+95;
    x.fillStyle="#fff";x.font="700 96px Montserrat,system-ui,sans-serif";x.fillText(p.codigo.split("").join(" "),W/2,by);
    x.fillStyle="#A9A9B3";x.font="600 34px Montserrat,system-ui,sans-serif";
    x.fillText("Muestra este QR en la puerta",W/2,by+70);
    if(p.rp){x.fillText("Tu RP: "+p.rp,W/2,by+118)}
    if(p.mesa){x.fillStyle="#fff";x.font="700 44px Montserrat,system-ui,sans-serif";x.fillText("Mesa "+p.mesa,W/2,by+180);x.fillStyle="#A9A9B3";x.font="600 28px Montserrat,system-ui,sans-serif";x.fillText("La ubicación puede cambiar según la noche",W/2,by+222)}
    return c;
  });
}
function aBlob(c){return new Promise(function(ok){c.toBlob(ok,"image/png")})}
function limpiaWa(t){var d=String(t||"").replace(/\D/g,"");return d.length===10?"52"+d:d}

/* mostrar({codigo,nombre,noche,rp,telefono,titulo,done}) */
function mostrar(p){
  if(!p||!p.codigo){return}
  PHE.close();
  var ov=el("div",null,"phe"),b=el("div",null,"phe-b");ov.appendChild(b);
  b.appendChild(el("h2",p.titulo||"Reserva guardada"));
  b.appendChild(el("div","Este es el pase de "+(p.nombre||"tu cliente")+". Mándaselo por WhatsApp: con ese QR entra más rápido.","s"));
  var prev=el("img");prev.style.cssText="width:100%;border-radius:16px;border:1px solid #24242B;display:block";prev.alt="Pase con QR";b.appendChild(prev);
  var msg=el("div",null,"phe-m");b.appendChild(msg);
  var row=el("div",null,"phe-r");b.appendChild(row);
  var blob=null,canvas=null;
  var txt="Tu pase para "+club()+(p.noche?" ("+fmtNoche(p.noche)+")":"")+". Código: "+p.codigo+". Muéstralo en la puerta.";
  var send=el("button","Enviar imagen por WhatsApp"),chat=el("button","Abrir chat con el cliente","g"),dl=el("button","Descargar imagen","g"),ok=el("button","Listo","g");
  if(!p.telefono)chat.style.display="none";
  row.appendChild(send);row.appendChild(chat);row.appendChild(dl);row.appendChild(ok);
  function bajar(){var a=document.createElement("a");a.href=URL.createObjectURL(blob);a.download="pase-"+p.codigo+".png";document.body.appendChild(a);a.click();a.remove()}
  function chatWa(){window.open("https://wa.me/"+limpiaWa(p.telefono)+"?text="+encodeURIComponent(txt),"_blank","noopener")}
  send.onclick=function(){
    if(!blob)return;
    var f=new File([blob],"pase-"+p.codigo+".png",{type:"image/png"});
    if(navigator.canShare&&navigator.canShare({files:[f]})){
      navigator.share({files:[f],text:txt}).catch(function(e){if(e&&e.name!=="AbortError")msg.textContent="No se pudo abrir WhatsApp. Usa Descargar imagen."});
    }else{
      bajar();msg.style.color="#8fe3b0";msg.textContent="Imagen descargada. Se abre el chat: adjúntala ahí.";if(p.telefono)setTimeout(chatWa,500);
    }
  };
  chat.onclick=chatWa;dl.onclick=function(){if(blob)bajar()};
  ok.onclick=function(){ov.remove();if(p.done)p.done()};
  ov.onclick=function(e){if(e.target===ov){ov.remove();if(p.done)p.done()}};
  document.body.appendChild(ov);
  dibujar(p).then(function(c){canvas=c;prev.src=c.toDataURL("image/png");return aBlob(c)}).then(function(bl){blob=bl}).catch(function(){msg.textContent="No se pudo dibujar el pase. Código: "+p.codigo});
}
window.PHP={mostrar:mostrar,dibujar:dibujar};
})();
