// Ventana emergente para mostrar cartas (sobres, lotes, compras e intercambios)
import { rutaCarta } from './estado.js'
import { monto } from './ui.js'

const $ = (id) => document.getElementById(id)

export function iniciarPopup() {
  $('cerrar-resultado').onclick = () => ($('popup').hidden = true)
}

// cartas: [{id, nombre, rareza, archivo, nueva}]   recursos: {creditos, monedas} (opcional)
export function mostrarResultado({ cartas, recursos = null, texto }) {
  const fila = $('cartas-sobre')
  const rec = $('recursos-sobre')
  fila.innerHTML = ''
  rec.innerHTML = ''
  rec.hidden = true
  fila.classList.toggle('muchas', cartas.length > 4)
  $('popup-texto').textContent = texto ?? (cartas.length > 1 ? 'Toca cada carta para voltearla' : 'Toca la carta para voltearla')
  let volteadas = 0
  const flips = []
  const todas = $('voltear-todas')

  function voltear(flip) {
    if (flip.classList.contains('volteada')) return
    flip.classList.add('volteada')
    volteadas++
    if (volteadas === cartas.length) {
      todas.hidden = true
      if (recursos && (recursos.creditos || recursos.monedas)) mostrarRecursos(recursos)
    }
  }

  cartas.forEach((c) => {
    const flip = document.createElement('div')
    flip.className = 'flip'
    flip.dataset.rareza = c.rareza

    const interior = document.createElement('div')
    interior.className = 'flip-interior'

    const atras = document.createElement('img')
    atras.className = 'cara atras'
    atras.src = 'img/ui/reverso.webp'
    atras.alt = 'Carta'

    const frente = document.createElement('div')
    frente.className = 'cara frente'
    const img = document.createElement('img')
    img.src = rutaCarta(c.archivo)
    img.decoding = 'async'
    img.alt = c.nombre
    frente.appendChild(img)
    if (c.nueva) {
      const b = document.createElement('span')
      b.className = 'nueva'
      b.textContent = '¡NUEVA!'
      frente.appendChild(b)
    }

    interior.append(atras, frente)
    flip.appendChild(interior)
    flip.onclick = () => voltear(flip)
    flips.push(flip)
    fila.appendChild(flip)
  })

  // con varias cartas se puede voltear todo de una vez
  todas.hidden = cartas.length < 2
  todas.onclick = () => flips.forEach((f, i) => setTimeout(() => voltear(f), i * 90))

  $('popup').hidden = false
  $('popup').querySelector('.modal-caja').scrollTop = 0
}

function mostrarRecursos(r) {
  const rec = $('recursos-sobre')
  if (r.creditos) rec.append(monto(`+${r.creditos}`, 'creditos', 'recurso creditos'))
  if (r.monedas) rec.append(monto(`+${r.monedas}`, 'monedas', 'recurso monedas'))
  rec.hidden = false
}
