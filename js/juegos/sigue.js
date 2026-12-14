// MINIJUEGO: SIGUE LA CARTA. Se muestra una carta, se tapa, se mezclan 3 cartas y hay que tocar donde quedo. 5 rondas.
// Cada ronda se mezcla mas y mas rapido.
import { el } from '../ui.js'
import { rutaCarta } from '../estado.js'
import { barajar, entre } from './util.js'

const RONDAS = 5

function crearCarta(carta, pos, esObjetivo) {
  const nodo = el('div', 'mem-carta sig-carta')
  nodo.setAttribute('role', 'button')
  const interior = el('div', 'mem-int')
  const atras = el('div', 'mem-cara mem-atras')
  const a = el('img'); a.src = 'img/ui/reverso.webp'; a.alt = ''; a.draggable = false
  atras.appendChild(a)
  const frente = el('div', 'mem-cara mem-frente')
  frente.dataset.rareza = carta.rareza
  const f = el('img'); f.src = rutaCarta(carta.archivo); f.alt = carta.nombre; f.draggable = false
  frente.appendChild(f)
  interior.append(atras, frente)
  nodo.appendChild(interior)
  const s = { nodo, pos, esObjetivo }
  if (esObjetivo) nodo.dataset.objetivo = '1'
  nodo.style.setProperty('--pos', pos)
  return s
}

const mover = (s, pos) => { s.pos = pos; s.nodo.style.setProperty('--pos', pos) }

export async function jugar(zona, ctx) {
  let aciertos = 0

  const barra = el('div', 'juego-barra')
  const lblRonda = el('span')
  const lblAciertos = el('span')
  barra.append(lblRonda, lblAciertos)
  const msg = el('p', 'sig-msg')
  const mesa = el('div', 'sig-mesa')
  zona.append(barra, msg, mesa)

  for (let r = 1; r <= RONDAS; r++) {
    lblRonda.textContent = `Ronda ${r} de ${RONDAS}`
    lblAciertos.textContent = `Aciertos: ${aciertos}`
    const tres = barajar(ctx.cartas).slice(0, 3)
    const lugares = barajar([0, 1, 2])
    const slots = tres.map((c, i) => crearCarta(c, lugares[i], i === 0))
    mesa.replaceChildren(...slots.map((s) => s.nodo))
    const objetivo = slots[0]

    // 1. se muestra la carta a seguir
    msg.textContent = 'Memoriza esta carta...'
    mesa.style.setProperty('--dur', '400ms')
    await ctx.esperar(300); ctx.vivo()
    objetivo.nodo.classList.add('volteada')
    await ctx.esperar(1500); ctx.vivo()
    objetivo.nodo.classList.remove('volteada')
    await ctx.esperar(600); ctx.vivo()

    // 2. se mezclan (cada ronda: mas cambios y mas rapido)
    msg.textContent = '¡Síguela con la vista!'
    const cambios = 4 + 2 * (r - 1)
    const dur = 520 - 70 * (r - 1)
    mesa.style.setProperty('--dur', `${dur}ms`)
    for (let i = 0; i < cambios; i++) {
      const a = entre(0, 2)
      let b = entre(0, 2)
      while (b === a) b = entre(0, 2)
      const pa = slots[a].pos
      mover(slots[a], slots[b].pos)
      mover(slots[b], pa)
      await ctx.esperar(dur + 60); ctx.vivo()
    }

    // 3. hay que tocar donde quedo
    msg.textContent = '¿Dónde quedó? ¡Tócala!'
    const elegida = await new Promise((resolve) => {
      slots.forEach((s) => { s.nodo.onclick = () => { slots.forEach((x) => (x.nodo.onclick = null)); resolve(s) } })
    })
    ctx.vivo()
    const bien = elegida.esObjetivo
    elegida.nodo.classList.add('volteada', bien ? 'acertada' : 'fallada')
    if (!bien) objetivo.nodo.classList.add('volteada', 'acertada')
    if (bien) aciertos++
    msg.textContent = bien ? '¡Bien!' : 'Era esa...'
    await ctx.esperar(1100); ctx.vivo()
  }
  lblAciertos.textContent = `Aciertos: ${aciertos}`
  return { puntaje: aciertos * (100 / RONDAS), texto: `${aciertos} de ${RONDAS} aciertos` }
}
