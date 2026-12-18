// TIENDA: Cartas de la hora | Sobres (suelto, x5, x10) | Paquetes (creditos -> monedas + sobres) | Vender repetidas
import { supabase } from './supabase.js'
import { estado, rutaCarta, cargarJugador, cargarInventario } from './estado.js'
import { mostrarResultado } from './popup.js'
import { abrirYMostrar } from './sobres.js'
import { el, ico, conIcono, monto, aviso } from './ui.js'
import { ofertas, hayOferta, precioConOferta, textoDescuento, tiempoRestante } from './ofertas.js'

const $ = (id) => document.getElementById(id)
const SECCIONES = { baja: 'Básica', media: 'Media', alta: 'Premium' }
const PESTANAS = [['cartas', 'Cartas'], ['sobres', 'Sobres'], ['paquetes', 'Paquetes'], ['vender', 'Vender']]
let seccion = 'cartas'
let datos = null
let cargando = false
let ultimoIntento = 0

export function iniciarTienda() {
  cargarOfertas()
  setInterval(tick, 1000)
  // llegaron (o cambiaron) las ofertas de la hora: si la tienda ya es de otra hora se recarga, si no se redibuja
  document.addEventListener('ofertas-cambio', () => {
    if (!datos) return
    if (new Date(datos.hora).getTime() !== new Date(ofertas.hora).getTime()) cargarOfertas()
    else renderTienda()
  })
}

// ---------- ayudas para las ofertas ----------
// Banner rosado "¡OFERTA!" con cuenta atras (el reloj lo mueve ofertas.js)
function bannerOferta() {
  const d = el('div', 'banner-oferta')
  const r = el('span', 'oferta-reloj', tiempoRestante())
  d.append(`🔥 ¡OFERTA! ${textoDescuento()} por`, r)
  return d
}

// Precio dentro de un boton: si hay rebaja, el precio normal sale tachado
function precioEnBoton(b, normal, final, tipo) {
  if (final < normal) b.replaceChildren(el('s', 'precio-tachado', String(normal)), `${final} `, ico(tipo))
  else conIcono(b, `${final}`, tipo)
}

// Igual pero como etiqueta suelta (para los paquetes)
function precioNodo(normal, final, tipo) {
  if (final >= normal) return monto(normal, tipo)
  const s = el('span', 'monto')
  s.append(el('s', 'precio-tachado', String(normal)), `${final} `, ico(tipo))
  return s
}

async function cargarOfertas() {
  if (cargando) return
  cargando = true
  ultimoIntento = Date.now()
  const { data, error } = await supabase.rpc('ver_tienda')
  cargando = false
  if (error) {
    $('tienda').textContent = 'No se pudo cargar la tienda: ' + error.message
    return
  }
  datos = data
  renderTienda()
}

function tick() {
  if (!datos) return
  const ms = new Date(datos.siguiente) - Date.now()
  if (ms <= 0) {
    if (Date.now() - ultimoIntento > 5000) cargarOfertas()
    return
  }
  const c = $('tienda-contador')
  if (c) {
    const s = Math.floor(ms / 1000)
    c.textContent = `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`
  }
}

async function refrescarTodo() {
  await cargarJugador()
  await cargarInventario()
  await cargarOfertas()
  document.dispatchEvent(new Event('inventario-cambio'))
}

async function llamar(nombre, args) {
  const { data, error } = await supabase.rpc(nombre, args)
  if (error) { aviso(error.message, 'error'); return null }
  return data ?? true
}

export function renderTienda() {
  const cont = $('tienda')
  cont.innerHTML = ''
  if (!datos) { cont.textContent = 'Cargando tienda...'; return }

  const tabs = el('div', 'subtabs cuatro')
  for (const [clave, texto] of PESTANAS) {
    const b = el('button', clave === seccion ? 'activo' : '', texto)
    b.onclick = () => { seccion = clave; renderTienda() }
    // globito "%" en las pestañas que tienen oferta ahora
    const conOferta = clave === 'cartas' ? datos.oferta : hayOferta(clave)
    if (['cartas', 'sobres', 'paquetes'].includes(clave) && conOferta) b.appendChild(el('i', 'badge oferta', '%'))
    tabs.appendChild(b)
  }
  cont.appendChild(tabs)

  if (seccion === 'cartas') cartasDeLaHora(cont)
  else if (seccion === 'sobres') sobres(cont)
  else if (seccion === 'paquetes') paquetes(cont)
  else vender(cont)
  tick()
}

// ---------- 1. Cartas de la hora (se pagan con creditos) ----------
function cartasDeLaHora(cont) {
  const j = estado.jugador
  const s1 = el('section', 'panel')
  const cab = el('div', 'tienda-cab')
  cab.append(el('h2', '', 'Cartas de esta hora'))
  const reloj = el('span', 'contador'); reloj.id = 'tienda-contador'
  cab.append(reloj)
  s1.appendChild(cab)
  if (datos.oferta) s1.appendChild(bannerOferta())

  const fila = el('div', 'ofertas')
  for (const o of datos.ofertas) {
    const caja = el('div', 'oferta')
    caja.appendChild(el('small', 'seccion', SECCIONES[o.seccion]))
    if (!o.carta) {
      caja.appendChild(el('div', 'sin-stock', 'Sin stock por ahora'))
    } else {
      const slot = el('div', 'slot')
      slot.dataset.rareza = o.carta.rareza
      const img = el('img'); img.loading = 'lazy'; img.src = rutaCarta(o.carta.archivo); img.alt = o.carta.nombre
      slot.appendChild(img)
      if (o.comprada) slot.classList.add('agotada')
      caja.appendChild(slot)
      caja.appendChild(el('div', 'nombre-carta', o.carta.nombre))
      const b = el('button', 'chico')
      if (o.comprada) b.textContent = 'Comprada'; else precioEnBoton(b, o.precio_normal ?? o.precio, o.precio, 'creditos')
      b.disabled = o.comprada || j.creditos < o.precio
      b.onclick = async () => {
        b.disabled = true
        const r = await llamar('comprar_carta', { p_slot: o.slot })
        if (r) {
          mostrarResultado({ cartas: [r.carta], texto: '¡Compra realizada! Toca la carta' })
          await refrescarTodo()
        } else {
          b.disabled = false
        }
      }
      caja.appendChild(b)
    }
    fila.appendChild(caja)
  }
  s1.appendChild(fila)
  s1.appendChild(el('small', 'nota', 'Cada carta se compra una vez por hora. Puedes comprar repetidas para intercambiarlas.'))
  cont.appendChild(s1)
}

// ---------- 2. Sobres (se pagan con monedas) ----------
function sobres(cont) {
  const j = estado.jugador
  const unidad = Number((estado.config.precio_sobre ?? { monedas: 500 }).monedas)
  const lotes = estado.config.lotes_sobre ?? []
  const opciones = [{ n: 1, monedas: unidad }, ...lotes]

  const p = el('section', 'panel')
  p.appendChild(el('h2', '', 'Sobres'))
  if (hayOferta('sobres')) p.appendChild(bannerOferta())
  const lista = el('div', 'tiendas-sobres')
  for (const o of opciones) {
    const caja = el('div', 'sobre-oferta')
    const pila = el('div', 'pila')
    for (let i = 0; i < Math.min(o.n, 3); i++) {
      const img = el('img'); img.src = 'img/ui/sobre.webp'; img.alt = ''; img.loading = 'lazy'
      pila.appendChild(img)
    }
    caja.appendChild(pila)
    caja.appendChild(el('strong', '', o.n === 1 ? '1 sobre' : `${o.n} sobres`))
    const desc = Math.round((1 - o.monedas / (unidad * o.n)) * 100)
    const final = precioConOferta('sobres', o.monedas)
    if (final < o.monedas) caja.appendChild(el('small', 'etiqueta-oferta', `🔥 ${textoDescuento()}`))
    else caja.appendChild(el('small', desc > 0 ? 'ahorro' : 'sin-ahorro', desc > 0 ? `-${desc}%` : 'Cada sobre: 2 cartas + recursos'))
    const b = el('button', '')
    precioEnBoton(b, o.monedas, final, 'monedas')
    b.disabled = j.monedas < final
    b.onclick = async () => {
      b.disabled = true
      if (o.n === 1) await abrirYMostrar('abrir_sobre', { p_pago: 'monedas' })
      else await abrirYMostrar('comprar_lote', { p_n: o.n }, false, { texto: `¡${o.n} sobres abiertos!` })
      renderTienda()
    }
    caja.appendChild(b)
    lista.appendChild(caja)
  }
  p.appendChild(lista)
  p.appendChild(el('small', 'nota', 'Tus sobres gratis y los que ganes de premio se abren desde Inicio.'))
  cont.appendChild(p)
}

// ---------- 3. Paquetes (creditos -> monedas y a veces sobres) + protector de racha ----------
function paquetes(cont) {
  const j = estado.jugador
  const lista = estado.config.paquetes ?? []
  const base = lista.length ? lista[0].monedas / lista[0].creditos : 1

  const p = el('section', 'panel')
  p.appendChild(el('h2', '', 'Paquetes de monedas'))
  if (hayOferta('paquetes')) p.appendChild(bannerOferta())
  for (const k of lista) {
    const final = precioConOferta('paquetes', k.creditos)
    const fila = el('div', 'paquete')
    const info = el('div', 'paquete-info')
    const linea = el('div', 'paquete-linea')
    linea.append(precioNodo(k.creditos, final, 'creditos'), el('span', 'flecha', '→'), monto(k.monedas, 'monedas'))
    if (k.sobres > 0) linea.append(el('span', 'extra-sobres', `+ 📦 ×${k.sobres}`))
    info.appendChild(linea)
    const bono = Math.round((k.monedas / (k.creditos * base) - 1) * 100)
    if (bono > 0) info.appendChild(el('small', 'ahorro', `+${bono}% de bono`))
    const b = el('button', 'chico', 'Comprar')
    b.disabled = j.creditos < final
    b.onclick = async () => {
      b.disabled = true
      const r = await abrirYMostrar('comprar_paquete', { p_id: k.id }, false, { texto: '¡Paquete comprado! Tus sobres' })
      if (r) aviso(`+${r.monedas_paquete} monedas`, 'ok')
      renderTienda()
    }
    fila.append(info, b)
    p.appendChild(fila)
  }
  if (!lista.length) p.appendChild(el('p', 'vacio', 'No hay paquetes disponibles.'))
  cont.appendChild(p)

  // protector de racha
  const cfg = estado.config.precio_protector ?? { monedas: 500, maximo: 3 }
  const pr = el('section', 'panel')
  pr.appendChild(el('h2', '', 'Protector de racha'))
  const f = el('div', 'paquete')
  const info = el('div', 'paquete-info')
  info.appendChild(el('strong', '', '🛡️ Salva tu racha si faltas 1 día'))
  info.appendChild(el('small', 'nota-fila', `Tienes ${j.protectores ?? 0} de ${cfg.maximo}`))
  const b = el('button', 'chico'); conIcono(b, `${cfg.monedas}`, 'monedas')
  b.disabled = j.monedas < cfg.monedas || (j.protectores ?? 0) >= cfg.maximo
  b.onclick = async () => {
    b.disabled = true
    if (await llamar('comprar_protector')) { aviso('¡Protector comprado!', 'ok'); await refrescarTodo() } else b.disabled = false
  }
  f.append(info, b)
  pr.appendChild(f)
  cont.appendChild(pr)
}

// ---------- 4. Vender repetidas (se cobra en monedas) ----------
function vender(cont) {
  const precios = estado.config.precio_venta ?? {}
  const s3 = el('section', 'panel')
  s3.appendChild(el('h2', '', 'Vender repetidas'))
  const repes = estado.cartas.filter((c) => (estado.inventario.get(c.id)?.cantidad ?? 0) > 1 && precios[c.rareza] != null)
  if (!repes.length) {
    s3.appendChild(el('p', 'vacio', 'No tienes repetidas por ahora.'))
  }
  for (const c of repes) {
    const n = estado.inventario.get(c.id).cantidad - 1
    const p = precios[c.rareza] ?? 0
    const f = el('div', 'venta')
    const img = el('img'); img.loading = 'lazy'; img.src = rutaCarta(c.archivo); img.alt = c.nombre
    const info = el('div', 'venta-info')
    const sm = el('small', '', `Repetidas: ${n} · `); sm.append(monto(p, 'monedas'), ' c/u')
    info.append(el('strong', '', `#${c.id} ${c.nombre}`), sm)
    const b1 = el('button', 'chico', 'Vender 1')
    b1.onclick = async () => { b1.disabled = true; if (await llamar('vender_carta', { p_carta: c.id, p_cantidad: 1 })) await refrescarTodo() }
    f.append(img, info, b1)
    if (n > 1) {
      const bt = el('button', 'chico secundario'); conIcono(bt, `Todas (${p * n})`, 'monedas')
      bt.onclick = async () => {
        if (!confirm(`¿Vender ${n} copias de ${c.nombre} por ${p * n} monedas?`)) return
        bt.disabled = true
        if (await llamar('vender_carta', { p_carta: c.id, p_cantidad: n })) await refrescarTodo()
      }
      f.appendChild(bt)
    }
    s3.appendChild(f)
  }
  cont.appendChild(s3)
}
