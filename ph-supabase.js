/* Conecta las páginas con Supabase. Las páginas siguen llamando igual que antes;
   aquí se traducen esas llamadas a las funciones de la base de datos.
   La "key" que mandan las páginas es el TOKEN de sesión que dejó panel.html al entrar. */
(function(){
  var C = window.PH_CONFIG || {};
  if (!C.url || !C.anon) return;
  var base = C.url.replace(/\/+$/, "");
  var MARK = base + "/ph";
  var native = window.fetch.bind(window);
  function rpc(fn, body){
    var h = {"Content-Type":"application/json","apikey":C.anon};
    if (C.anon.indexOf("eyJ") === 0) h["Authorization"] = "Bearer " + C.anon;
    return native(base + "/rest/v1/rpc/" + fn, {method:"POST", headers:h, body:JSON.stringify(body)});
  }
  window.PH_RPC = function(fn, body){ return rpc(fn, body).then(function(r){ return r.json(); }); };
  var QK = "ph_cola";
  function cola(){ try{ return JSON.parse(localStorage.getItem(QK)||"[]"); }catch(e){ return []; } }
  function guarda(a){ try{ localStorage.setItem(QK, JSON.stringify(a)); }catch(e){} }
  function vacia(){
    var a = cola(); if (!a.length || !navigator.onLine) return;
    guarda([]);
    a.forEach(function(p){
      rpc("ph_registrar", {p:p}).then(function(r){ if(!r.ok) throw 0; }).catch(function(){ guarda(cola().concat([p])); });
    });
  }
  window.addEventListener("online", vacia); setTimeout(vacia, 1500);
  function salir(){
    ["ph_token","ph_key_puerta","ph_key_dueno"].forEach(function(k){ try{ localStorage.removeItem(k); }catch(e){} });
    if (!/panel\.html$/.test(location.pathname) && !/index\.html$|\/$/.test(location.pathname)) location.href = "panel.html";
  }
  window.fetch = function(u, o){
    if (typeof u === "string" && u.indexOf(MARK) === 0) {
      var m = (o && o.method || "GET").toUpperCase();
      if (m === "POST") {                       // registro de un invitado
        var p; try{ p = JSON.parse(o.body); }catch(e){ return Promise.reject(e); }
        return rpc("ph_registrar", {p:p}).then(function(r){
          if (!r.ok) throw new Error("registro");
          return r;
        }).catch(function(e){ guarda(cola().concat([p])); return new Response("{}"); });
      }
      var q = new URL(u).searchParams, datos = null;
      try{ datos = q.get("datos") ? JSON.parse(q.get("datos")) : null; }catch(e){}
      return rpc("ph_api", {
        p_action:q.get("action")||"ping", p_token:q.get("key")||"", p_code:q.get("code"),
        p_noche:q.get("noche"), p_desde:q.get("desde"), p_hasta:q.get("hasta"), p_nota:q.get("nota"), p_datos:datos
      }).then(function(r){
        return r.clone().json().then(function(j){ if (j && j.msg === "Sesión vencida") salir(); return r; }, function(){ return r; });
      });
    }
    return native(u, o);
  };
})();
