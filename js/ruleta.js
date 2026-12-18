// RULETA DE LA SUERTE: 8 premios, 1 giro cada hora.
// El premio lo decide el servidor (girar_ruleta); aqui solo se dibuja la ruleta y se anima hasta el casillero ganador.
// Se coloca sola arriba de la pantalla de Inicio, no hace falta tocar el HTML.
import { supabase } from './supabase.js'
import { reloj, ahora, cargarJugador } from './estado.js'
import { el, aviso, monto } from './ui.js'

const SVGNS = 'http://www.w3.org/2000/svg'
const COLORES = ['#6c3be0', '#2f9bff', '#ff3d81', '#e89a00', '#2fbf6a', '#b44cff', '#ff7a3d', '#1fb8b0']
const DURACION = 5000          // ms que dura el giro
const NUM_CASILLAS = 8
const GRADOS = 360 / NUM_CASILLAS

let datos = null               // {premios, proximo}
let proximo = null             // Date: cuando se podra volver a girar (null = ya se puede)
let girando = false
let giroTotal = 0              // grados acumulados de la rueda
let avisoListoMostrado = true
let ui = {}

// ---------- dibujo ----------
const svg = (tag, attrs = {}) => {
  const n = document.createElementNS(SVGNS, tag)
  for (const [k, v] of Object.entries(attrs)) n.setAttribute(k, v)
  return n
}

// punto a "a" grados desde arriba, en sentido horario
const punto = (r, a) => [r * Math.sin((a * Math.PI) / 180), -r * Math.cos((a * Math.PI) / 180)]

// Imagenes de tu juego (las mismas de la tienda). Si alguna no carga, se usa el emoji.
const IMAGENES = {
  monedas:  { src: 'img/ui/monedas.webp',  emoji: '🪙' },
  creditos: { src: 'img/ui/creditos.webp', emoji: '💎' },
  sobres:   { src: 'img/ui/sobre.webp',    emoji: '📦' }
}

function iconoSvg(tipo, x, y, tam) {
  const d = IMAGENES[tipo]
  const img = svg('image', { x, y, width: tam, height: tam, href: d.src, preserveAspectRatio: 'xMidYMid meet' })
  img.addEventListener('error', () => {
    const t = svg('text', { x: x + tam / 2, y: y + tam * 0.8, 'text-anchor': 'middle', 'font-size': tam * 0.85 })
    t.textContent = d.emoji
    img.replaceWith(t)
  })
  return img
}

function etiquetaCasilla(p) {
  const tipos = ['monedas', 'creditos', 'sobres'].filter((t) => p[t])
  if (tipos.length > 1) return { tipos, abajo: 'GRANDE' }
  const t = tipos[0]
  return { tipos, abajo: t === 'sobres' ? `×${p.sobres}` : String(p[t]) }
}

function dibujarRueda(premios) {
  const s = svg('svg', { viewBox: '-102 -102 204 204', class: 'ruleta-svg' })
  premios.forEach((p, i) => {
    const centro = i * GRADOS
    const [x1, y1] = punto(100, centro - GRADOS / 2)
    const [x2, y2] = punto(100, centro + GRADOS / 2)
    s.appendChild(svg('path', {
      d: `M0,0 L${x1},${y1} A100,100 0 0 1 ${x2},${y2} Z`,
      fill: p.grande ? '#e89a00' : COLORES[i % COLORES.length],
      stroke: '#fff', 'stroke-width': 1.5, 'stroke-opacity': 0.55
    }))
    const t = etiquetaCasilla(p)
    const g = svg('g', { transform: `rotate(${centro}) translate(0,-66)` })
    if (t.tipos.length > 1) {                       // premio grande: dos iconos juntos
      g.append(iconoSvg(t.tipos[0], -25, -20, 24), iconoSvg(t.tipos[1], 1, -20, 24))
    } else {
      g.append(iconoSvg(t.tipos[0], -15, -24, 30))
    }
    const b = svg('text', { x: 0, y: 20, 'text-anchor': 'middle', 'font-size': t.abajo.length > 4 ? 10 : 15, class: 'ruleta-txt num' })
    b.textContent = t.abajo
    g.append(b)
    s.appendChild(g)
  })
  s.appendChild(svg('circle', { cx: 0, cy: 0, r: 100, fill: 'none', stroke: '#ffdf5e', 'stroke-width': 4 }))
  s.appendChild(svg('circle', { cx: 0, cy: 0, r: 14, fill: '#2a1858', stroke: '#ffdf5e', 'stroke-width': 3 }))
  return s
}

const ESTILOS = `
#panel-ruleta { margin: 14px 0; text-align: center; }
#panel-ruleta .ruleta-cab { display: flex; justify-content: space-between; align-items: center; gap: 10px; margin-bottom: 4px; }
#panel-ruleta .ruleta-cab h2 { margin: 0; }
.ruleta-zona { position: relative; width: min(300px, 82%); aspect-ratio: 1; margin: 10px auto 14px; }
.ruleta-rueda { width: 100%; height: 100%; border-radius: 50%; box-shadow: 0 6px 0 #1a0d3f, 0 14px 26px #000a;
  transition: transform ${DURACION}ms cubic-bezier(.1, .65, .08, 1); will-change: transform; }
.ruleta-svg { width: 100%; height: 100%; display: block; }
.ruleta-txt { fill: #fff; font-family: var(--titulo); paint-order: stroke; stroke: #0007; stroke-width: 2.5px; stroke-linejoin: round; }
.ruleta-flecha { position: absolute; top: -12px; left: 50%; transform: translateX(-50%); width: 0; height: 0; z-index: 2;
  border-left: 13px solid transparent; border-right: 13px solid transparent; border-top: 26px solid #ffc928;
  filter: drop-shadow(0 3px 0 #7a4300) drop-shadow(0 4px 5px #0009); }
#panel-ruleta button.listo { animation: ruleta-pulso 1.2s ease-in-out infinite; }
@keyframes ruleta-pulso { 50% { transform: scale(1.05); } }
#panel-ruleta .ruleta-nota { color: var(--suave); font-size: .85rem; margin: 8px 0 0; display: block; }
.ruleta-ganaste .sobre-img { height: 1.3em; vertical-align: middle; }
.ruleta-ganaste .premio { font-size: 1.6rem; display: inline-flex; gap: 12px; margin: 6px 0 14px; font-family: var(--titulo); }
`

function construirPanel() {
  const p = el('section', 'panel')
  p.id = 'panel-ruleta'

  const cab = el('div', 'ruleta-cab')
  cab.append(el('h2', '', '🎡 Ruleta de la suerte'))
  ui.reloj = el('span', 'contador', '--:--:--')
  cab.append(ui.reloj)

  ui.zona = el('div', 'ruleta-zona')
  ui.rueda = el('div', 'ruleta-rueda')
  ui.zona.append(ui.rueda, el('div', 'ruleta-flecha'))

  ui.boton = el('button', '', 'Cargando...')
  ui.boton.disabled = true
  ui.boton.onclick = girar

  ui.nota = el('small', 'ruleta-nota', 'Gira una vez cada hora y gana monedas, créditos o sobres.')
  p.append(cab, ui.zona, ui.boton, ui.nota)
  ui.panel = p
  return p
}

function colocarPanel() {
  const panel = construirPanel()
  const inicio = document.getElementById('vista-inicio') ?? document.querySelector('main')
  inicio.prepend(panel)
}

// ---------- estado y reloj ----------
const hhmmss = (ms) => {
  const s = Math.max(0, Math.floor(ms / 1000))
  const p = (n) => String(n).padStart(2, '0')
  return `${p(Math.floor(s / 3600))}:${p(Math.floor(s / 60) % 60)}:${p(s % 60)}`
}

function pintarEstado() {
  if (!datos || girando) return
  const falta = proximo ? proximo.getTime() - ahora() : 0
  const lista = falta <= 0
  ui.reloj.textContent = lista ? '¡Lista!' : hhmmss(falta)
  ui.boton.disabled = !lista
  ui.boton.textContent = lista ? '¡Girar!' : 'Vuelve cuando termine el reloj'
  ui.boton.classList.toggle('listo', lista)
  if (lista && !avisoListoMostrado) {
    avisoListoMostrado = true
    aviso('🎡 ¡Tu ruleta está lista!', 'ok')
  }
  if (!lista) avisoListoMostrado = false
}

async function cargar() {
  const { data, error } = await supabase.rpc('ver_ruleta')
  if (error) { ui.boton.textContent = 'Ruleta no disponible'; ui.nota.textContent = error.message; return }
  reloj.desfase = new Date(data.ahora) - Date.now()
  proximo = data.proximo ? new Date(data.proximo) : null
  if (!datos || datos.premios.length !== data.premios.length) {
    ui.rueda.replaceChildren(dibujarRueda(data.premios))
  }
  datos = data
  pintarEstado()
}

// ---------- girar ----------
async function girar() {
  if (girando || !datos) return
  girando = true
  ui.boton.disabled = true
  ui.boton.classList.remove('listo')
  ui.boton.textContent = 'Girando...'

  const { data, error } = await supabase.rpc('girar_ruleta')
  if (error) {
    aviso(error.message, 'error')
    girando = false
    await cargar()
    return
  }

  // el servidor ya eligio el casillero: la rueda da varias vueltas y se detiene con ese casillero arriba
  const centro = data.indice * GRADOS
  const margen = (Math.random() - 0.5) * (GRADOS * 0.6)
  const base = Math.ceil(giroTotal / 360) * 360
  giroTotal = base + 360 * 5 + (360 - centro) + margen
  ui.rueda.style.transform = `rotate(${giroTotal}deg)`

  await new Promise((r) => setTimeout(r, DURACION + 250))

  proximo = new Date(data.proximo)
  reloj.desfase = new Date(data.ahora) - Date.now()
  girando = false
  await cargarJugador()          // ahora si se actualizan monedas, creditos y sobres guardados
  mostrarGanaste(data.premio)
  pintarEstado()
}

function mostrarGanaste(premio) {
  const fondo = el('div', 'modal')
  const caja = el('div', 'modal-caja ruleta-ganaste')
  const nodo = el('span', 'premio')
  if (premio.creditos) nodo.append(monto(premio.creditos, 'creditos'))
  if (premio.monedas) nodo.append(monto(premio.monedas, 'monedas'))
  if (premio.sobres) {
    const sb = el('span', 'monto')
    const img = el('img', 'sobre-img'); img.src = IMAGENES.sobres.src; img.alt = 'Sobres'
    img.onerror = () => img.replaceWith(IMAGENES.sobres.emoji)
    sb.append(`${premio.sobres} `, img)
    nodo.append(sb)
  }
  caja.append(el('h3', '', '¡Ganaste!'), nodo)
  if (premio.sobres) caja.append(el('p', '', 'Tus sobres se guardan: ábrelos desde Inicio.'))
  const ok = el('button', '', '¡Genial!')
  const cerrar = () => fondo.remove()
  ok.onclick = cerrar
  fondo.onclick = (e) => { if (e.target === fondo) cerrar() }
  caja.appendChild(ok)
  fondo.appendChild(caja)
  document.body.appendChild(fondo)
}

export function iniciarRuleta() {
  const st = document.createElement('style')
  st.textContent = ESTILOS
  document.head.appendChild(st)
  colocarPanel()
  setInterval(pintarEstado, 1000)
  document.addEventListener('visibilitychange', () => { if (!document.hidden && !girando) cargar() })
  cargar()
}
