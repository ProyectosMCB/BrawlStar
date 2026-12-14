// ALBUM: 15 hojas con huecos. Hoja 1 = carta #1, hojas 2-13 de 9 cartas (2-109),
// hoja 14 = 110-112 + figuras de EVENTO 113-118, hoja 15 = figuras de EVENTO 119-127
// (las 15 se ganan en el evento del dia 30, una por mes).
// Si algun dia hay cartas mayores a 127, aparecen en hojas extra solo cuando el jugador ya tiene alguna.
import { supabase } from './supabase.js'
import { estado, rutaCarta, cargarInventario } from './estado.js'
import { aviso } from './ui.js'

export const TOTAL = 127
const rango = (a, b) => Array.from({ length: b - a + 1 }, (_, i) => a + i)

const BASE = (() => {
  const p = [[1]]
  for (let i = 2; i <= 109; i += 9) p.push(rango(i, i + 8))
  p.push(rango(110, 118))   // hoja 14: ultra, tiempo limitado y 6 figuras de evento
  p.push(rango(119, 127))   // hoja 15: edicion especial
  return p
})()

// Cartas que se ganan en el evento del dia 30 (editable en la tabla "configuracion", clave evento_cartas)
export const idsEvento = () => {
  const c = estado.config.evento_cartas
  return Array.isArray(c) && c.length ? c : [113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 127]
}

// Hojas visibles ahora: las 15 fijas + las extra (mayores a 127) que ya se hayan desbloqueado
export function paginas() {
  const extras = estado.cartas.filter((c) => c.id > TOTAL).map((c) => c.id).sort((a, b) => a - b)
  const hojas = [...BASE]
  for (let i = 0; i < extras.length; i += 9) {
    const grupo = extras.slice(i, i + 9)
    if (grupo.some((id) => (estado.inventario.get(id)?.cantidad ?? 0) > 0)) hojas.push(grupo)
  }
  return hojas
}

const NOMBRES = {
  inicial: 'Inicial', especial: 'Especial', superespecial: 'Superespecial', epico: 'Épico',
  mitico: 'Mítico', legendario: 'Legendario', ultra: 'Ultra', limitada: 'Tiempo limitado',
  personalizada: 'Edición especial'
}

// Rareza de una carta: la de la base de datos; si aun no existe, se deduce por el numero
export function rarezaDe(id) {
  const c = estado.cartas.find((x) => x.id === id)
  if (c) return c.rareza
  if (id > 112) return 'personalizada'
  if (id === 1) return 'inicial'
  if (id <= 9) return 'especial'
  if (id <= 19) return 'superespecial'
  if (id <= 49) return 'epico'
  if (id <= 94) return 'mitico'
  if (id <= 109) return 'legendario'
  if (id <= 111) return 'ultra'
  return 'limitada'
}

// Texto que se ve en el hueco y en el titulo de la hoja
export function etiquetaDe(id) {
  if (idsEvento().includes(id)) return 'Evento'
  return NOMBRES[rarezaDe(id)]
}

let pagina = 0
let recien = null   // carta recien pegada (para animarla)

const $ = (id) => document.getElementById(id)
function el(tag, clase, texto) {
  const e = document.createElement(tag)
  if (clase) e.className = clase
  if (texto !== undefined) e.textContent = texto
  return e
}

export function irACarta(id) {
  pagina = Math.max(0, paginas().findIndex((p) => p.includes(id)))
  renderAlbum()
}

export async function pegarCarta(id) {
  const { error } = await supabase.rpc('pegar_carta', { p_carta: id })
  if (error) { aviso(error.message, 'error'); return false }
  recien = id
  await cargarInventario()
  document.dispatchEvent(new Event('inventario-cambio'))
  return true
}

// Desde "Figuras": abre la hoja correcta, espera un instante y pega con animacion
export async function pegarConAnimacion(id) {
  irACarta(id)
  await new Promise((r) => setTimeout(r, 450))
  return pegarCarta(id)
}

function cambiarPagina(delta) {
  const nueva = pagina + delta
  if (nueva < 0 || nueva >= paginas().length) return
  pagina = nueva
  renderAlbum(delta > 0 ? 'der' : 'izq')
}

export function renderAlbum(direccion) {
  const cont = $('album')
  cont.innerHTML = ''

  const hojas = paginas()
  if (pagina >= hojas.length) pagina = hojas.length - 1
  // el avance cuenta solo las 112 cartas base (las de edicion especial son un extra)
  const pegadas = [...estado.inventario.entries()].filter(([id, i]) => i.pegada && id <= TOTAL).length
  const ids = hojas[pagina]

  // barra superior
  const barra = el('div', 'album-barra')
  const prev = el('button', 'chico', '◀'); prev.disabled = pagina === 0; prev.onclick = () => cambiarPagina(-1)
  const sig = el('button', 'chico', '▶'); sig.disabled = pagina === hojas.length - 1; sig.onclick = () => cambiarPagina(1)
  const titulo = el('div', 'album-titulo')
  titulo.append(el('strong', '', `Hoja ${pagina + 1} de ${hojas.length}`))
  const rarezas = [...new Set(ids.map(etiquetaDe))].join(' · ')
  titulo.append(el('small', '', rarezas))
  barra.append(prev, titulo, sig)
  cont.appendChild(barra)

  // progreso
  const prog = el('div', 'progreso')
  const relleno = el('div', 'progreso-relleno')
  relleno.style.width = `${(pegadas / TOTAL) * 100}%`
  prog.appendChild(relleno)
  cont.append(prog, el('p', 'progreso-texto', `Pegadas: ${pegadas} de ${TOTAL}`))

  // hoja con huecos
  const hoja = el('div', `hoja g${ids.length === 9 ? 9 : ids.length === 1 ? 1 : 3}`)
  if (direccion) hoja.classList.add(direccion === 'der' ? 'entra-der' : 'entra-izq')

  for (const id of ids) {
    const carta = estado.cartas.find((c) => c.id === id)
    const inv = estado.inventario.get(id)
    const tiene = (inv?.cantidad ?? 0) > 0
    const pegada = inv?.pegada ?? false

    const slot = el('div', 'hueco')
    slot.dataset.rareza = rarezaDe(id)
    if (idsEvento().includes(id)) slot.classList.add('evento')

    if (pegada && carta) {
      slot.classList.add('lleno')
      if (id === recien) slot.classList.add('recien')
      const img = el('img'); img.loading = 'lazy'; img.src = rutaCarta(carta.archivo); img.alt = carta.nombre
      slot.appendChild(img)
    } else if (tiene && carta) {
      slot.classList.add('listo')
      const img = el('img', 'fantasma'); img.loading = 'lazy'; img.src = rutaCarta(carta.archivo); img.alt = carta.nombre
      slot.append(img, el('span', 'etiqueta', 'Toca para pegar'))
      slot.onclick = () => pegarCarta(id)
    } else {
      if (id > TOTAL) slot.append(el('span', 'numero', '?'), el('span', 'rareza-txt', NOMBRES.personalizada))
      else slot.append(el('span', 'numero', `#${id}`), el('span', 'rareza-txt', etiquetaDe(id)))
    }
    hoja.appendChild(slot)
  }
  cont.appendChild(hoja)
  if (ids.some((id) => idsEvento().includes(id))) {
    cont.appendChild(el('p', 'nota-evento', '🎉 Las figuras de Evento se ganan completando las misiones del evento del día 30 de cada mes (lo ves en Inicio).'))
  }
  recien = null

  // deslizar para pasar de hoja (celular)
  let x0 = null
  hoja.addEventListener('touchstart', (e) => (x0 = e.touches[0].clientX), { passive: true })
  hoja.addEventListener('touchend', (e) => {
    if (x0 === null) return
    const dx = e.changedTouches[0].clientX - x0
    if (Math.abs(dx) > 60) cambiarPagina(dx < 0 ? 1 : -1)
    x0 = null
  })
}
