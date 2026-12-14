/* ===== CONFIGURACIÓN DEL CLUB — es lo único que se cambia para un antro nuevo (junto con config.js y logo.png) ===== */
window.CLUB={
  nombre:"Penthouse",          // nombre del antro: reemplaza "Penthouse" en todas las páginas
  promo:"Golden Ticket",       // nombre de la promoción/sorteo: reemplaza "Golden Ticket"
  color:"#CA0215",             // color principal de la marca
  color2:"#ff2a3d",            // versión más clara (títulos pequeños y detalles)
  legal:{razon:"",domicilio:"",correo:""},   // datos del responsable para el aviso de privacidad
  instagram:"",whatsapp:""
};
(function(){
  var C=window.CLUB,R=document.documentElement;
  if(C.color)R.style.setProperty("--red",C.color);
  if(C.color2)R.style.setProperty("--red2",C.color2);
  var pairs=[];
  if(C.nombre&&C.nombre!=="Penthouse")pairs.push([/Penthouse/g,C.nombre]);
  if(C.promo&&C.promo!=="Golden Ticket")pairs.push([/Golden Ticket/g,C.promo]);
  if(!pairs.length)return;
  function sub(s){for(var i=0;i<pairs.length;i++)s=s.replace(pairs[i][0],pairs[i][1]);return s}
  function go(){
    document.title=sub(document.title);
    var w=document.createTreeWalker(document.body,NodeFilter.SHOW_TEXT,{acceptNode:function(n){var p=n.parentNode&&n.parentNode.nodeName;return p==="SCRIPT"||p==="STYLE"?NodeFilter.FILTER_REJECT:NodeFilter.FILTER_ACCEPT}}),n,L=[];
    while((n=w.nextNode()))L.push(n);
    L.forEach(function(t){var v=sub(t.nodeValue);if(v!==t.nodeValue)t.nodeValue=v});
    document.querySelectorAll("[alt],[aria-label],[title],[placeholder]").forEach(function(e){["alt","aria-label","title","placeholder"].forEach(function(a){var v=e.getAttribute(a);if(v){var s=sub(v);if(s!==v)e.setAttribute(a,s)}})});
  }
  function fix(root){
    var w=document.createTreeWalker(root,NodeFilter.SHOW_TEXT,null),n,L=[];
    while((n=w.nextNode()))if(n.parentNode&&n.parentNode.nodeName!=="SCRIPT"&&n.parentNode.nodeName!=="STYLE")L.push(n);
    L.forEach(function(t){var v=sub(t.nodeValue);if(v!==t.nodeValue)t.nodeValue=v});
  }
  function watch(){
    new MutationObserver(function(ms){ms.forEach(function(m){m.addedNodes.forEach(function(a){
      if(a.nodeType===3){var v=sub(a.nodeValue);if(v!==a.nodeValue)a.nodeValue=v}else if(a.nodeType===1)fix(a)})})}).observe(document.body,{childList:true,subtree:true});
  }
  function start(){go();watch()}
  if(document.readyState==="loading")document.addEventListener("DOMContentLoaded",start);else start();
})();
