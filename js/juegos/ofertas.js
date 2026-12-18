// OFERTAS RELAMPAGO: cada hora el servidor decide si hay oferta (mitad de precio) en Cartas, Sobres y/o Paquetes.
// Este archivo pregunta que ofertas hay, avisa con una notificacion, pone un globito en "Tienda"
// y ofrece funciones para que tienda.js pinte los precios rebajados.
import { supabase } from './supabase.js'
import { estado, reloj, ahora } from './estado.js'
import { el, aviso } from './ui.js'

const NOMBRES = { cartas: 'Cartas', sobres: 'Sobres', paquetes: 'Paquetes' }
const TIPOS = ['cartas', 'sobres', 'paquetes']

export const ofertas = { hora: null, siguiente: null, descuento: 50, cartas: false, sobres: false, paquetes: false }

let cargando = false
let ultimoIntento = 0
let vistaActual = 'inicio'

// ---------- consultas para otros archivos ----------
// ¿Hay oferta ahora mismo en esta seccion? (si ya paso la hora y aun no se actualizo, cuenta como terminada)
export function hayOferta(tipo) {
  return !!ofertas[tipo] && !!ofertas.siguiente && ahora() < new Date(ofertas.siguiente).getTime()
}

// Mismo calculo que hace el servidor (redondea hacia arriba)
export function precioConOferta(tipo, precio) {
  if (!hayOferta(tipo)) return precio
  return Math.max(1, Math.ceil((precio * (100 - ofertas.descuento)) / 100))
}

export const cantidadOfertas = () => TIPOS.filter(hayOferta).length

export function textoDescuento() {
  return ofertas.descuento === 50 ? 'Mitad de precio' : `-${ofertas.descuento}%`
}

// "mm:ss" que faltan para que termine la oferta
export function tiempoRestante() {
  if (!ofertas.siguiente) return '--:--'
  const ms = new Date(ofertas.siguiente) - ahora()
  const s = Math.max(0, Math.floor(ms / 1000))
  return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`
}

// ---------- vistos / avisados (para no repetir el globito y la notificacion en la misma hora) ----------
const leer = (k) => { try { return localStorage.getItem(k) } catch { return null } }
const guardar = (k, v) => { try { localStorage.setItem(k, v) } catch { /* nada */ } }
const claveHora = () => String(new Date(ofertas.hora).getTime())
const clave = (nombre) => `${nombre}:${estado.jugador?.id ?? ''}`

// ---------- globito en el boton "Tienda" ----------
function botonTienda() {
  return document.querySelector('.menu button[data-vista="tienda"]')
}

function pintarGlobito() {
  const b = botonTienda()
  if (!b) return
  let g = document.getElementById('badge-ofertas')
  if (!g) {
    g = el('i', 'badge'); g.id = 'badge-ofertas'
    g.hidden = true
    b.appendChild(g)
  }
  const n = cantidadOfertas()
  const visto = leer(clave('ofertas_vistas')) === claveHora()
  g.textContent = String(n)
  g.hidden = n === 0 || visto
}

function marcarVisto() {
  if (!ofertas.hora) return
  guardar(clave('ofertas_vistas'), claveHora())
  pintarGlobito()
}

// ---------- notificacion al empezar una oferta ----------
function avisarNuevas() {
  const n = cantidadOfertas()
  if (!n || leer(clave('ofertas_avisadas')) === claveHora()) return
  guardar(clave('ofertas_avisadas'), claveHora())
  const lista = TIPOS.filter(hayOferta).map((t) => NOMBRES[t])
  const que = lista.length > 1 ? lista.slice(0, -1).join(', ') + ' y ' + lista[lista.length - 1] : lista[0]
  aviso(`🔥 ¡Oferta! ${que}: ${textoDescuento().toLowerCase()} por 1 hora`, 'ok')
}

// ---------- carga ----------
async function cargar() {
  if (cargando) return
  cargando = true
  ultimoIntento = Date.now()
  const { data, error } = await supabase.rpc('ver_ofertas')
  cargando = false
  if (error || !data) return        // si falla, no pasa nada: la tienda funciona con precios normales
  reloj.desfase = new Date(data.ahora) - Date.now()
  ofertas.hora = data.hora
  ofertas.siguiente = data.siguiente
  ofertas.descuento = data.descuento
  for (const t of TIPOS) ofertas[t] = !!data[t]

  if (vistaActual === 'tienda') marcarVisto()
  pintarGlobito()
  avisarNuevas()
  document.dispatchEvent(new Event('ofertas-cambio'))
}

function tick() {
  if (!ofertas.siguiente) return
  // cuando termina la hora, se pide la nueva (con un respiro para no insistir)
  if (ahora() >= new Date(ofertas.siguiente).getTime() && Date.now() - ultimoIntento > 4000) cargar()
  // reloj de las ofertas que se estan mostrando
  document.querySelectorAll('.oferta-reloj').forEach((n) => { n.textContent = tiempoRestante() })
}

const ESTILOS = `
.banner-oferta { display: flex; align-items: center; justify-content: center; gap: 8px; flex-wrap: wrap; margin: 0 0 12px; padding: 8px 12px;
  border-radius: 14px; background: linear-gradient(#ff5a96, #d81b60); border: 3px solid #ffd0e2; color: #fff; text-align: center;
  font: normal 400 1.05rem var(--titulo); box-shadow: 0 3px 0 #8e0b3c; animation: pulso-oferta 1.6s ease-in-out infinite; }
.banner-oferta .oferta-reloj { background: #0006; padding: 2px 10px; border-radius: 999px; font-variant-numeric: tabular-nums; }
@keyframes pulso-oferta { 50% { transform: scale(1.015); box-shadow: 0 3px 0 #8e0b3c, 0 0 18px #ff3d81aa; } }
.precio-tachado { text-decoration: line-through; opacity: .65; margin-right: 4px; font-size: .85em; }
.etiqueta-oferta { display: inline-block; background: #ff3d81; color: #fff; font: normal 400 .85rem var(--titulo); padding: 1px 9px; border-radius: 8px; }
.subtabs button .badge.oferta { background: #ff3d81; }
`

export function iniciarOfertas() {
  const s = document.createElement('style')
  s.textContent = ESTILOS
  document.head.appendChild(s)

  document.addEventListener('vista', (e) => {
    vistaActual = e.detail
    if (vistaActual === 'tienda') marcarVisto()
  })
  document.addEventListener('visibilitychange', () => { if (!document.hidden) cargar() })
  setInterval(tick, 1000)
  cargar()
}
