// Escaner del Sniper: calcula el EZ SNIPER de cualquier moneda en una sesion de grafico INVISIBLE dentro de TradingView
// (la misma conexion que usa la app), lee sus tablas y borra la sesion. No toca el grafico ni el diseño del usuario.
// Usa exactamente los ajustes del EZ SNIPER que estan en el grafico abierto.
(() => {
  if (window.__ezEsc && window.__ezEsc.version === 9) return 'ya';
  const E = { version: 9, n: 0, activas: 0, logs: new Set(), capT: 0 };

  function indicador() {
    const m = window.TradingViewApi._activeChartWidgetWV.value()._chartWidget.model().model();
    return m.dataSources().find(x => x.metaInfo && x.metaInfo() && /^EZ (SNIPER|T.CTICO)$/.test(x.metaInfo().shortDescription));
  }

  // simbolo: "BINANCE:SOLUSDT.P"; res: "5", "60", "D"...; espera: ms maximos; velas: cuantas velas carga (300 = rapido;
  // muchas mas para que la tabla ESTADISTICAS cuente el mismo historial que el grafico)
  E.escanear = (simbolo, res, espera, velas) => new Promise((ok) => {
    const t = indicador();
    if (!t) return ok({ error: 'sin_indicador' });
    const api = window.TradingViewApi._chartApiInstance;
    const S = 'cs_ezesc' + (++E.n) + Math.random().toString(36).slice(2, 7);
    const celdas = new Map();
    const etiquetas = new Map();      // etiquetas del grafico (Long 2/3, Short 3/3...), con su x comprimida
    const tiempos = new Map();        // indice de vela -> hora (segundos) de apertura
    const barras = new Map();         // indice de vela -> [hora, high, low, close] (la misma barra se actualiza: gana la ultima)
    let indices = [];                 // x comprimida -> indice real de vela (lo manda TradingView junto a los dibujos)
    let completo = false, graficos = 0, error = null, quieto = null, fin = false;
    E.activas++;
    const cerrar = (motivo) => {
      if (fin) return;
      fin = true;
      clearTimeout(quieto); clearTimeout(tope);
      try { api.removeStudy(S, 'st1'); } catch (e) {}
      try { api.removeSeries(S, 'sds_1'); } catch (e) {}
      try { api.chartDeleteSession(S); } catch (e) {}
      try { api.removeSession(S); } catch (e) {}
      E.activas--;
      const filas = [];
      celdas.forEach(c => { if (c.t) filas.push([c.tid, c.row, c.col, c.t, c.tc, c.bgc, c.colspan || 1, c.tha || 'left']); });
      // señales dibujadas en el grafico: [texto, hora de la vela donde nacio] y hora de la ultima vela (para saber cuanto hace)
      const senales = [];
      etiquetas.forEach(c => {
        const t = String(c.t || '').trim();
        if (/^(Long|Short) \d\/3$/.test(t)) { const hora = tiempos.get(indices[c.x]); if (hora) senales.push([t, hora]); }
      });
      let ultima = 0;
      tiempos.forEach(h => { if (h > ultima) ultima = h; });
      // ultimas 60 barras de la serie, ordenadas por hora: [hora_s, high, low, close]
      const velasOut = Array.from(barras.values()).sort((a, b) => a[0] - b[0]).slice(-60);
      ok({ sim: simbolo, res: res, motivo: motivo, error: error, completo: completo, filas: filas, senales: senales, ultima: ultima, velas: velasOut });
    };
    const tope = setTimeout(() => cerrar('tiempo'), espera || 30000);
    const alEstudio = (msg) => {
      try {
        if (!msg) return;
        if (msg.method === 'study_error') { error = JSON.stringify(msg.params || '').slice(0, 300); return cerrar('error'); }
        if (msg.method === 'study_completed') completo = true;
        const ns = msg.params && msg.params.nonseries;
        if (ns && ns.d && ns.d.indexOf('graphicsCmds') >= 0) {
          const g = JSON.parse(ns.d).graphicsCmds || {};
          for (const er of (g.erase || [])) {
            if (er.action === 'all') celdas.clear();
            else if (er.type === 'dwgtablecells') celdas.delete(er.id);
          }
          for (const grupo of ((g.create || {}).dwgtablecells || [])) for (const c of grupo.data) celdas.set(c.id, c);
          for (const er of (g.erase || [])) { if (er.action === 'all') etiquetas.clear(); else if (er.type === 'dwglabels') etiquetas.delete(er.id); }
          for (const grupo of ((g.create || {}).dwglabels || [])) for (const c of grupo.data) etiquetas.set(c.id, c);
          if (Array.isArray(ns.indexes) && ns.indexes.length >= indices.length) indices = ns.indexes;
          graficos++;
        }
        // cuando ya termino el calculo y llego la tabla, espera un momento sin cambios y cierra
        if (completo && graficos > 0) { clearTimeout(quieto); quieto = setTimeout(() => cerrar('ok'), 700); }
      } catch (e) { error = String(e); cerrar('error'); }
    };
    try {
      api.createSession(S, { onMessage: () => {} });
      api.chartCreateSession(S, '');
      api.resolveSymbol(S, 'sds_sym_1', '=' + JSON.stringify({ symbol: simbolo, adjustment: 'splits' }), (m) => {
        if (m && m.method === 'symbol_error') { error = 'simbolo'; cerrar('error'); }
      });
      api.createSeries(S, 'sds_1', 's1', 'sds_sym_1', String(res), velas || 300, null, (m) => {
        if (m && m.method === 'series_error') { error = 'serie'; cerrar('error'); }
        if (m && m.method === 'data_update' && m.params && m.params.plots) for (const b of m.params.plots) { tiempos.set(b.index, b.value[0]); barras.set(b.index, [b.value[0], b.value[2], b.value[3], b.value[4]]); }
      });
      const creado = api.createStudy(S, 'st1', 'st1', 'sds_1', t._studyName.value(), t._inputs, alEstudio, t._studySpec());
      if (!creado) { error = 'limite_estudios'; cerrar('error'); }
    } catch (e) { error = String(e); cerrar('error'); }
  });

  // ---- mantenimiento de memoria de TradingView ----
  // TradingView guarda en listas SIN limite cada mensaje de sus conexiones (historial de depuracion para reportar errores). Cada sesion
  // invisible del escaner deja ~65 KB ahi: a las ~5 h la pestaña del grafico se cierra con "process ran out of memory".
  // Aqui se localizan esas listas (un instante, escuchando a quien las llena) y se recortan a las ultimas 150 lineas.
  E.capturarLogs = (ms) => new Promise((ok) => {
    const orig = Array.prototype.push;
    Array.prototype.push = function () {
      if (arguments.length === 1) {
        try { const a = arguments[0]; if (a && typeof a === 'object' && 'subSystemId' in a && 'timestamp' in a) E.logs.add(this); } catch (e) {}
      }
      return orig.apply(this, arguments);
    };
    setTimeout(() => { Array.prototype.push = orig; E.capT = Date.now(); ok(E.logs.size); }, ms || 3000);
  });
  E.limpiarLogs = () => {
    let quitadas = 0;
    E.logs.forEach((a) => { try { if (a.length > 400) { quitadas += a.length - 150; a.splice(0, a.length - 150); } } catch (e) {} });
    return quitadas;
  };
  // devuelve [lineas quitadas, MB de memoria JS en uso]; vuelve a buscar las listas cada 30 min y tras recargar la pagina
  E.mantener = async () => {
    if (!E.logs.size || Date.now() - E.capT > 1800000) await E.capturarLogs(3000);
    const q = E.limpiarLogs();
    return [q, Math.round(performance.memory.usedJSHeapSize / 1048576)];
  };

  window.__ezEsc = E;
  return 'cargado';
})()
