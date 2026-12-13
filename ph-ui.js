/* Logo centrado y grande en todas las páginas del personal (se ve bien en celular y en PC) */
(function(){
  var css=".phlogo{display:flex;justify-content:center;padding:18px 16px 4px}.phlogo img{display:block;width:min(300px,62vw);height:auto}"+
    "@media(min-width:900px){.phlogo{padding:28px 16px 8px}.phlogo img{width:380px}}"+
    ".wrap>h1:first-child,.wrap>a.back+h1{display:none}";
  var st=document.createElement("style");st.textContent=css;document.head.appendChild(st);
  function go(){
    if(document.querySelector(".logo,.phlogo"))return;
    var d=document.createElement("a");d.className="phlogo";d.href="sitio.html";d.setAttribute("aria-label","Penthouse");
    var i=document.createElement("img");i.src="logo.png";i.alt="Penthouse";d.appendChild(i);
    document.body.insertBefore(d,document.body.firstChild);
  }
  if(document.body)go();else document.addEventListener("DOMContentLoaded",go);
})();
