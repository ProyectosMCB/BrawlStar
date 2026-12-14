// Utilidades de interfaz: iconos de moneda (PNG con respaldo en emoji), avisos y creador de elementos
import { ahora } from './estado.js'

// Si la imagen existe se usa; si no, se muestra el emoji.
// Creditos = moneda premium (tienda, sobres). Monedas = moneda comun (vender repetidas, sobres).
const ICONOS = {
  creditos: { png: 'img/ui/creditos.webp', emoji: '💎', nombre: 'Créditos' },
  monedas:  { png: 'img/ui/monedas.webp',  emoji: '🪙', nombre: 'Monedas' }
}
const fallaron = new Set()   // PNG que no cargaron: ya no se vuelven a pedir

export const nombreMoneda = (tipo) => ICONOS[tipo].nombre

export function el(tag, clase, texto) {
  const e = document.createElement(tag)
  if (clase) e.className = clase
  if (texto !== undefined) e.textContent = texto
  return e
}

export function ico(tipo) {
  const d = ICONOS[tipo]
  const s = el('span', `ico ico-${tipo}`)
  s.title = d.nombre
  if (d.png && !fallaron.has(tipo)) {
    const img = new Image()
    img.alt = d.nombre
    img.draggable = false
    img.onerror = () => { fallaron.add(tipo); s.textContent = d.emoji }
    img.src = d.png
    s.appendChild(img)
  } else {
    s.textContent = d.emoji
  }
  return s
}

// Pone "texto + icono" dentro de un boton o etiqueta
export function conIcono(nodo, texto, tipo) {
  nodo.replaceChildren(`${texto} `, ico(tipo))
  return nodo
}

// Cantidad con su icono: monto(100, 'monedas') -> "100 [icono]"
export function monto(n, tipo, clase = 'monto') {
  const s = el('span', clase)
  s.append(`${n} `, ico(tipo))
  return s
}

// Rellena los iconos fijos del HTML: <span data-ico="creditos"></span>
export function iconosFijos() {
  document.querySelectorAll('[data-ico]').forEach((n) => n.replaceChildren(ico(n.dataset.ico)))
}

// Aviso flotante breve (en lugar de alert)
export function aviso(texto, tipo = 'info') {
  let caja = document.getElementById('avisos')
  if (!caja) {
    caja = el('div'); caja.id = 'avisos'
    document.body.appendChild(caja)
  }
  const a = el('div', `aviso ${tipo}`, texto)
  caja.appendChild(a)
  setTimeout(() => { a.classList.add('saliendo'); setTimeout(() => a.remove(), 300) }, 3200)
}

export async function copiar(texto) {
  try {
    await navigator.clipboard.writeText(texto)
    return true
  } catch {
    const t = el('textarea'); t.value = texto
    t.style.position = 'fixed'; t.style.opacity = '0'
    document.body.appendChild(t); t.select()
    let ok = false
    try { ok = document.execCommand('copy') } catch { /* nada */ }
    t.remove()
    return ok
  }
}

// Premio {creditos, monedas, sobres} como texto: "+5 créditos · +100 monedas · +1 sobre"
export function textoPremio(p) {
  const t = []
  if (p?.creditos) t.push(`+${p.creditos} créditos`)
  if (p?.monedas) t.push(`+${p.monedas} monedas`)
  if (p?.sobres) t.push(`+${p.sobres} sobre${p.sobres > 1 ? 's' : ''}`)
  return t.join(' · ')
}

// Premio {creditos, monedas, sobres} dibujado con sus iconos
export function premioNodo(p) {
  const s = el('span', 'premio')
  if (p.creditos) s.append(monto(p.creditos, 'creditos'))
  if (p.monedas) s.append(monto(p.monedas, 'monedas'))
  if (p.sobres) s.append(el('span', 'monto', `${p.sobres} 📦`))
  return s
}

// Cuenta atras hasta una fecha: "2d 03:20:11" (usa el reloj del servidor)
export function cuentaAtras(hasta) {
  const s = Math.max(0, Math.floor((new Date(hasta) - ahora()) / 1000))
  const p = (n) => String(n).padStart(2, '0')
  const d = Math.floor(s / 86400)
  const h = Math.floor(s / 3600) % 24
  return (d > 0 ? `${d}d ` : '') + `${p(h)}:${p(Math.floor(s / 60) % 60)}:${p(s % 60)}`
}
