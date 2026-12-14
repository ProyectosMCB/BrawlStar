// EVENTO MENSUAL (el dia 30 de cada mes, hora de Lima).
// Antes de que empiece: contador en Inicio. Cuando el contador llega a 0 se abre el panel con 5 misiones
// que se desbloquean una tras otra (cada una da premios). Al terminar las 5 se reclama una figura exclusiva.
// Todo lo decide el servidor (funciones ver_evento, reclamar_evento_mision y reclamar_figura_evento).
import { supabase } from './supabase.js'
import { reloj, ahora, cargarJugador, cargarInventario } from './estado.js'
import { el, aviso, textoPremio, premioNodo, cuentaAtras } from './ui.js'
import { mostrarResultado } from './popup.js'

const $ = (id) => document.getElementById(id)

let ev = null           // ultimo estado que mando el servidor
let fallo = null
let ocupado = false
let recargando = false

export function iniciarEvento() {
  document.addEventListener('vista', (e) => { if (e.detail === 'inicio') cargar() })
  // abrir sobres o pegar cartas puede avanzar la mision actual
  let t = null
  document.addEventListener('inventario-cambio', () => { clearTimeout(t); t = setTimeout(cargar, 500) })
  setInterval(() => { if (!document.hidden && (!ev || ev.estado === 'activo')) cargar() }, 60000)
  setInterval(tick, 1000)
  cargar()
}

// Cuantas cosas hay por reclamar en el evento (para el globito de Inicio)
export function pendientesEvento() {
  if (!ev || ev.estado !== 'activo') return 0
  const listas = ev.misiones.filter((m) => m.estado === 'activa' && m.progreso >= m.meta).length
  return listas + (ev.figura_lista ? 1 : 0)
}

async function cargar() {
  if (recargando) return
  recargando = true
  const { data, error } = await supabase.rpc('ver_evento')
  recargando = false
  if (error) { fallo = error.message; ev = null } else {
    fallo = null
    ev = data
    reloj.desfase = new Date(data.ahora) - Date.now()
  }
  render()
  document.dispatchEvent(new Event('evento-cambio'))
}

// cada segundo: mueve los relojes y, si el contador llego a 0, vuelve a pedir el estado (se abre o se cierra el evento)
function tick() {
  document.querySelectorAll('#inicio-evento [data-hasta]').forEach((n) => { n.textContent = cuentaAtras(n.dataset.hasta) })
  if (!ev) return
  const t = ahora()
  if (ev.estado === 'proximo' && t >= new Date(ev.inicio)) cargar()
  else if (ev.estado === 'activo' && t >= new Date(ev.fin)) cargar()
}

// ---------- reclamar ----------
async function reclamarMision(m) {
  if (ocupado) return
  ocupado = true
  const { data, error } = await supabase.rpc('reclamar_evento_mision')
  ocupado = false
  if (error) { aviso(error.message, 'error'); return }
  aviso(`¡Misión ${m.orden} del evento! ${textoPremio(data.premio)}`, 'ok')
  await cargarJugador()      // actualiza saldos y sobres guardados
  await cargar()
}

async function reclamarFigura() {
  if (ocupado) return
  ocupado = true
  const { data, error } = await supabase.rpc('reclamar_figura_evento')
  ocupado = false
  if (error) { aviso(error.message, 'error'); return }
  await cargarJugador()
  if (data.carta) {
    await cargarInventario()
    mostrarResultado({ cartas: [data.carta], texto: '¡Figura de evento! Tócala para voltearla' })
    document.dispatchEvent(new Event('inventario-cambio'))   // redibuja Album y Mis figuras
  } else {
    aviso(`Ya tienes todas las figuras de evento. ${textoPremio(data.premio)}`, 'ok')
  }
  await cargar()
}

// ---------- piezas ----------
function reloj1(hasta) {
  const r = el('div', 'evento-reloj')
  r.dataset.hasta = hasta
  r.textContent = cuentaAtras(hasta)
  return r
}

function cabecera(titulo, sub) {
  const c = el('div', 'evento-cab')
  const t = el('div', 'evento-titulo')
  t.append(el('h2', '', titulo), el('small', '', sub))
  c.append(el('span', 'evento-emoji', '🎉'), t)
  return c
}

function filaMision(m) {
  const lista = m.estado === 'activa' && m.progreso >= m.meta
  const f = el('div', 'mision evento-mision ' + (m.estado === 'reclamada' ? 'hecha' : lista ? 'lista' : m.estado === 'bloqueada' ? 'bloqueada' : 'activa'))
  f.appendChild(el('span', 'evento-num', m.estado === 'bloqueada' ? '🔒' : String(m.orden)))

  const cuerpo = el('div', 'mision-cuerpo')
  const cab = el('div', 'mision-cab')
  cab.appendChild(el('strong', '', m.titulo))
  if (m.estado !== 'bloqueada') cab.appendChild(el('small', '', `${Math.min(m.progreso, m.meta)}/${m.meta}`))
  cuerpo.appendChild(cab)
  if (m.estado !== 'bloqueada') {
    const b = el('div', 'barra-mision')
    const r = el('div', 'barra-mision-relleno')
    r.style.width = `${Math.min(100, (m.progreso / m.meta) * 100)}%`
    b.appendChild(r)
    cuerpo.appendChild(b)
  }
  cuerpo.appendChild(premioNodo(m.premio))
  f.appendChild(cuerpo)

  if (m.estado === 'reclamada') f.appendChild(el('span', 'sello ok', '✓'))
  else if (m.estado === 'activa') {
    const b = el('button', 'chico' + (lista ? ' exito' : ''), 'Reclamar')
    b.disabled = !lista
    b.onclick = () => reclamarMision(m)
    f.appendChild(b)
  }
  return f
}

function filaFigura() {
  const f = el('div', 'evento-figura' + (ev.figura_lista ? ' lista' : ev.figura_reclamada ? ' hecha' : ''))
  const mini = el('div', 'evento-carta')
  if (ev.figura_reclamada && ev.carta) {
    const img = el('img'); img.src = `img/cartas/${encodeURIComponent(ev.carta.archivo)}`; img.alt = ev.carta.nombre
    mini.appendChild(img)
  } else {
    mini.textContent = ev.figura_lista ? '🎴' : '🔒'
  }
  const txt = el('div', 'evento-figura-txt')
  const titulo = ev.figura_reclamada ? '¡Figura reclamada!' : 'Figura exclusiva'
  const sub = ev.figura_reclamada
    ? (ev.carta ? `${ev.carta.nombre}: pégala en tu álbum` : 'Ya tienes todas las figuras de evento')
    : ev.figura_lista ? '¡Completaste las misiones! Reclámala ahora' : `Completa las ${ev.total} misiones para ganarla`
  txt.append(el('strong', '', titulo), el('small', '', sub))
  f.append(mini, txt)
  if (!ev.figura_reclamada) {
    const b = el('button', ev.figura_lista ? 'exito' : '', 'Reclamar figura')
    b.disabled = !ev.figura_lista
    b.onclick = reclamarFigura
    f.appendChild(b)
  }
  return f
}

// ---------- dibujo ----------
function render() {
  const cont = $('inicio-evento')
  if (!cont) return
  cont.innerHTML = ''
  if (fallo) {
    const p = el('section', 'panel evento')
    p.appendChild(el('p', 'vacio', 'No se pudo cargar el evento: ' + fallo))
    cont.appendChild(p)
    return
  }
  if (!ev) return

  const panel = el('section', 'panel evento ' + ev.estado)
  const figuras = `Figuras de evento: ${ev.figuras}/${ev.figuras_total}`
  const dia = new Date(ev.inicio).toLocaleDateString('es-PE', { day: 'numeric', month: 'long', timeZone: 'America/Lima' })

  if (ev.estado === 'proximo') {
    panel.appendChild(cabecera('Evento especial', `Gana una figura exclusiva para tu álbum`))
    panel.appendChild(el('small', 'evento-aviso', `Próximamente: el evento comienza el ${dia} en`))
    panel.appendChild(reloj1(ev.inicio))
    panel.appendChild(el('p', 'nota', `${figuras}. Cuando el contador llegue a 0 se abrirán las ${ev.total} misiones del evento.`))
    if (ev.prueba) panel.appendChild(el('small', 'evento-prueba', '🧪 Evento de prueba'))
  } else {
    panel.appendChild(cabecera('¡Evento del día!', `Completa las misiones en orden y gana tu figura`))
    const fin = el('div', 'evento-fin')
    fin.append(el('small', '', 'Termina en'), reloj1(ev.fin))
    panel.appendChild(fin)
    ev.misiones.forEach((m) => panel.appendChild(filaMision(m)))
    panel.appendChild(filaFigura())
    panel.appendChild(el('p', 'nota', figuras))
    if (ev.prueba) panel.appendChild(el('small', 'evento-prueba', '🧪 Evento de prueba'))
  }
  cont.appendChild(panel)
}
