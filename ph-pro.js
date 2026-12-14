/* Apariencia común de las pantallas internas del personal (solo estilo: no cambia cómo funciona nada).
   Encabezado compacto con botón redondo de regreso, tarjetas y estados iguales, y pantallas vacías con intención. */
(function(){
  var css=
  ".phlogo{display:none!important}.wrap>h1{display:none!important}"+
  ".wrap{padding-top:16px!important}"+
  ".pro-h{display:flex;align-items:center;gap:12px;margin:0 0 18px;text-align:left}"+
  ".pro-h .back{width:44px;height:44px;min-height:0;padding:0!important;margin:0!important;border-radius:50%;flex:none;font-size:0!important;display:grid;place-items:center;background:#111114;border:1.5px solid #26262e;color:#fff}"+
  ".pro-h .back::before{content:'\\2190';font-size:19px;line-height:1;font-family:Montserrat,system-ui,sans-serif;font-weight:700}"+
  ".pro-h .back:active{border-color:var(--red)}"+
  ".pro-h h2{margin:0!important;font-size:25px;line-height:1.1;flex:1;min-width:0;text-align:left;letter-spacing:-.01em}"+
  ".pro-h img{height:15px;width:auto;opacity:.85;flex:none}"+
  "body .it{background:#111114;border:1px solid #22222a;border-radius:14px;padding:14px 16px;transition:border-color .15s,transform .1s}"+
  "body .it:hover{border-color:#34343e}body .it:active{transform:scale(.997)}"+
  "body .tag{font-size:10.5px;letter-spacing:.07em;padding:5px 11px;background:#23232b;color:#c9c9d3}"+
  "body .tag.in{background:#0f3a25;color:#6ff0a8}body .tag.no{background:#44121a;color:#ff9aa5}"+
  "body .box{border-radius:18px;border-color:#26262e}"+
  "body input,body select,body textarea{border-radius:12px}"+
  "#msg.vacio,.note.vacio{display:block;text-align:center;color:#8a8a96;font-weight:600;font-size:14px;line-height:1.5;border:1.5px dashed #2a2a33;border-radius:16px;padding:28px 18px;margin:14px 0;background:#0c0c0f}"+
  "#msg.vacio::before{content:'';display:block;width:34px;height:34px;margin:0 auto 10px;border-radius:50%;border:1.5px solid #3a3a44;background:radial-gradient(circle,#CA021533 0 35%,transparent 36%)}";
  var st=document.createElement("style");st.textContent=css;document.head.appendChild(st);
  function header(){
    var w=document.querySelector(".wrap");if(!w||w.querySelector(".pro-h"))return;
    var back=w.querySelector("a.back"),h2=w.querySelector("h2");if(!back||!h2)return;
    var h=document.createElement("div");h.className="pro-h";
    w.insertBefore(h,back);h.appendChild(back);h.appendChild(h2);
    var lg=document.createElement("img");lg.src="logo.png";lg.alt="Penthouse";h.appendChild(lg);
    back.setAttribute("aria-label","Volver");
  }
  var VACIO=/^(sin |a[uú]n no|ning[uú]n|no hay|todav[ií]a no)/i;
  function vacio(){
    var m=document.getElementById("msg");if(!m)return;
    function chk(){var t=(m.textContent||"").trim();m.classList.toggle("vacio",!!t&&VACIO.test(t)&&!/vencida|conexi/i.test(t))}
    new MutationObserver(chk).observe(m,{childList:true,characterData:true,subtree:true});chk();
  }
  function go(){header();vacio()}
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",go);else go();
})();
