// MINIJUEGO: ¿QUIEN ES? Se ve la silueta de una carta y hay que elegir el nombre correcto entre 4. 5 rondas.
import { el } from '../ui.js'
import { rutaCarta } from '../estado.js'
import { barajar } from './util.js'

const RONDAS = 5

export async function jugar(zona, ctx) {
  const elegidas = barajar(ctx.cartas).slice(0, RONDAS)
  let aciertos = 0

  const barra = el('div', 'juego-barra')
  const lblRonda = el('span')
  const lblAciertos = el('span')
  barra.append(lblRonda, lblAciertos)
  const cuerpo = el('div', 'quien-cuerpo')
  zona.append(barra, cuerpo)

  for (let r = 0; r < elegidas.length; r++) {
    lblRonda.textContent = `Ronda ${r + 1} de ${RONDAS}`
    lblAciertos.textContent = `Aciertos: ${aciertos}`
    const carta = elegidas[r]
    const otras = barajar(ctx.cartas.filter((c) => c.id !== carta.id)).slice(0, 3)
    const opciones = barajar([carta, ...otras])

    const acerto = await ronda(cuerpo, carta, opciones, ctx)
    ctx.vivo()
    if (acerto) aciertos++
  }
  lblAciertos.textContent = `Aciertos: ${aciertos}`
  return { puntaje: aciertos * (100 / RONDAS), texto: `${aciertos} de ${RONDAS} aciertos` }
}

function ronda(cuerpo, carta, opciones, ctx) {
  return new Promise((resolve) => {
    cuerpo.replaceChildren()
    const marco = el('div', 'quien-marco')
    const img = el('img', 'quien-img oculta')
    img.src = rutaCarta(carta.archivo); img.alt = 'Silueta'; img.draggable = false
    marco.appendChild(img)

    const lista = el('div', 'quien-opciones')
    const botones = []
    let respondida = false

    for (const o of opciones) {
      const b = el('button', 'secundario quien-op', o.nombre)
      b.type = 'button'
      b.onclick = async () => {
        if (respondida || ctx.abortado) return
        respondida = true
        const bien = o.id === carta.id
        img.classList.remove('oculta')
        b.classList.add(bien ? 'bien' : 'mal')
        if (!bien) botones.find((x) => x.dataset.id === String(carta.id))?.classList.add('bien')
        botones.forEach((x) => (x.disabled = true))
        await ctx.esperar(1100)
        resolve(bien)
      }
      b.dataset.id = String(o.id)
      botones.push(b)
      lista.appendChild(b)
    }
    cuerpo.append(marco, el('p', 'quien-pregunta', '¿Quién es este brawler?'), lista)
  })
}
