/* Iconos + dock superior del staff. Muestra solo lo que el rol puede usar (el servidor igual lo valida). */
(function(){
  var P={
    home:'<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
    scan:'<path d="M3 7V5a2 2 0 0 1 2-2h2M17 3h2a2 2 0 0 1 2 2v2M21 17v2a2 2 0 0 1-2 2h-2M7 21H5a2 2 0 0 1-2-2v-2"/><path d="M7 12h10"/>',
    calendar:'<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18"/>',
    calplus:'<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18M12 14v4M10 16h4"/>',
    users:'<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>',
    chart:'<path d="M3 3v18h18"/><path d="M7 15l4-4 3 3 5-6"/>',
    ticket:'<path d="M3 9a2 2 0 0 0 0 6v3a1 1 0 0 0 1 1h16a1 1 0 0 0 1-1v-3a2 2 0 0 1 0-6V6a1 1 0 0 0-1-1H4a1 1 0 0 0-1 1z"/><path d="M13 5v2M13 11v2M13 17v2"/>',
    image:'<rect x="3" y="3" width="18" height="18" rx="2"/><circle cx="9" cy="9" r="2"/><path d="m21 15-3.1-3.1a2 2 0 0 0-2.8 0L6 21"/>',
    shield:'<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/>',
    list:'<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
    qr:'<rect x="3" y="3" width="7" height="7" rx="1"/><rect x="14" y="3" width="7" height="7" rx="1"/><rect x="3" y="14" width="7" height="7" rx="1"/><path d="M14 14h3v3M21 14v.01M14 21h3M21 17v4"/>',
    map:'<path d="M3 6l6-3 6 3 6-3v15l-6 3-6-3-6 3z"/><path d="M9 3v15M15 6v15"/>',
    camera:'<path d="M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3z"/><circle cx="12" cy="13" r="3"/>',
    cameraoff:'<path d="M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3z"/><circle cx="12" cy="13" r="3"/><path d="M3 3l18 18"/>',
    check:'<path d="M20 6 9 17l-5-5"/>',
    download:'<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5M12 15V3"/>',
    share:'<path d="M4 12v7a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-7M16 6l-4-4-4 4M12 2v13"/>',
    copy:'<rect x="9" y="9" width="13" height="13" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/>',
    plus:'<path d="M12 5v14M5 12h14"/>',
    cake:'<path d="M20 21v-8a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8"/><path d="M4 16s.5-1 2-1 2.5 2 4 2 2.5-2 4-2 2.5 2 4 2 2-1 2-1"/><path d="M2 21h20"/><path d="M7 8v3M12 8v3M17 8v3"/><path d="M7 4h.01M12 4h.01M17 4h.01"/>',
    globe:'<circle cx="12" cy="12" r="10"/><path d="M2 12h20"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/>',
    eye:'<path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7-10-7-10-7z"/><circle cx="12" cy="12" r="3"/>'
  };
  function svg(n,s){return '<svg class="phi" viewBox="0 0 24 24" width="'+(s||18)+'" height="'+(s||18)+'" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'+(P[n]||"")+'</svg>'}
  var PHI=window.PHI={i:svg,
    /* pone el icono al inicio de todo elemento con data-ico (o del que se le pase) */
    deco:function(root){(root||document).querySelectorAll("[data-ico]").forEach(function(e){
      if(e.querySelector(":scope>.phi"))return;e.insertAdjacentHTML("afterbegin",svg(e.getAttribute("data-ico"),+e.getAttribute("data-ico-size")||18));e.classList.add("hasico")})},
    add:function(e,n,s){if(e&&!e.querySelector(":scope>.phi"))e.insertAdjacentHTML("afterbegin",svg(n,s));e.classList.add("hasico");return e}
  };
  var css=".phi{flex:none;vertical-align:-3px}.hasico{display:inline-flex;align-items:center;justify-content:center;gap:8px}"+
  "button.hasico,a.hasico.bt{display:inline-flex}.tile .phi{width:26px;height:26px;color:var(--red,#CA0215);margin-bottom:8px;display:block}"+
  "#phdock{position:sticky;top:0;z-index:50;background:rgba(10,10,10,.92);-webkit-backdrop-filter:blur(10px);backdrop-filter:blur(10px);border-bottom:1px solid #262626}"+
  "#phdock .in{display:flex;gap:6px;overflow-x:auto;padding:8px 10px;scrollbar-width:none;-webkit-overflow-scrolling:touch;max-width:1100px;margin:0 auto}"+
  "#phdock .in::-webkit-scrollbar{display:none}"+
  "#phdock a{flex:none;display:inline-flex;align-items:center;gap:7px;padding:9px 13px;border-radius:999px;color:#bdbdbd;text-decoration:none;font:700 12px/1 Montserrat,system-ui,sans-serif;letter-spacing:.06em;text-transform:uppercase;border:1px solid transparent;white-space:nowrap}"+
  "#phdock a:hover{color:#fff;background:#1a1a1a}#phdock a.on{background:var(--red,#CA0215);color:#fff}"+
  ".ov,.mod{top:var(--phdock,0px)!important}"+
  "@media(min-width:900px){#phdock .in{justify-content:center}#phdock a{padding:10px 16px;font-size:12.5px}}"+
  "@media(max-width:520px){#phdock a{flex-direction:column;gap:4px;padding:7px 11px;border-radius:12px;font-size:10px;letter-spacing:.03em}}";
  var st=document.createElement("style");st.textContent=css;document.head.appendChild(st);

  var ITEMS=[
    ["panel.html","home","Inicio",["admin","gerente","rp","hostess"]],
    ["puerta.html","scan","Puerta",["admin","gerente","hostess"]],
    ["reservas.html","calendar","Reservas",["admin","gerente"]],
    ["reservas.html","calplus","Registrar cliente",["rp"]],
    ["clientes.html","users","Clientes",["admin","gerente"]],
    ["reporte.html","chart","Reporte",["admin","gerente"]],
    ["rifa.html","ticket","Sorteo",["admin","gerente"]],
    ["contenido.html","image","Contenido",["admin","gerente","rp"]],
    ["panel.html#equipo","shield","Equipo",["admin"]],
    ["panel.html#bitacora","list","Bitácora",["admin"]],
    ["sitio.html","globe","Sitio web",["admin","gerente","rp","hostess"]]
  ];
  function rol(){try{var u=JSON.parse(localStorage.getItem("ph_user")||"null");return u&&u.rol&&localStorage.getItem("ph_token")?u.rol:""}catch(e){return""}}
  function page(){return (location.pathname.split("/").pop()||"index.html")}
  function refresh(){
    var old=document.getElementById("phdock");if(old)old.remove();document.documentElement.style.removeProperty("--phdock");
    var r=rol();if(!r||!document.body)return;
    var d=document.createElement("nav");d.id="phdock";d.setAttribute("aria-label","Menú del staff");
    var in_=document.createElement("div");in_.className="in";
    var pg=page(),h=location.hash;
    ITEMS.forEach(function(it){
      if(it[3].indexOf(r)<0)return;
      var f=it[0].split("#"),a=document.createElement("a");a.href=it[0];
      var on=f[0]===pg&&(f[1]?h==="#"+f[1]:(pg!=="panel.html"||!h));
      if(on){a.className="on";a.setAttribute("aria-current","page")}
      a.innerHTML=svg(it[1],18)+"<span>"+it[2]+"</span>";in_.appendChild(a);
    });
    d.appendChild(in_);document.body.insertBefore(d,document.body.firstChild);
    var setH=function(){document.documentElement.style.setProperty("--phdock",d.offsetHeight+"px")};setH();window.addEventListener("resize",setH);if(document.fonts&&document.fonts.ready)document.fonts.ready.then(setH);
    var on=in_.querySelector("a.on");if(on&&on.scrollIntoView){try{in_.scrollLeft=on.offsetLeft-in_.clientWidth/2+on.offsetWidth/2}catch(e){}}
  }
  PHI.refreshDock=refresh;
  window.addEventListener("hashchange",refresh);
  function go(){refresh();PHI.deco()}
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",go);else go();
})();
