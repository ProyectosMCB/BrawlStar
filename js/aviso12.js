// Aviso con imagen, visible 24 horas (hora de Peru).
// Para otra fecha u otra imagen, cambia solo estas 3 lineas.
const INICIO = new Date('2026-12-30T00:00:00-05:00')
const HORAS = 24
const IMAGEN = 'img/aviso.webp'

const FIN = new Date(INICIO.getTime() + HORAS * 3600000)
let fondo = null
let cerrado = false

function mostrar() {
  fondo = document.createElement('div')
  fondo.style.cssText = 'position:fixed;inset:0;z-index:9999;background:rgba(0,0,0,.85);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:16px;padding:16px'
  const img = document.createElement('img')
  img.src = IMAGEN
  img.alt = 'Aviso'
  img.style.cssText = 'max-width:100%;max-height:80vh;border-radius:12px'
  const boton = document.createElement('button')
  boton.textContent = 'Cerrar'
  boton.onclick = () => { cerrado = true; fondo.remove(); fondo = null }
  fondo.append(img, boton)
  document.body.appendChild(fondo)
}

function revisar() {
  const t = new Date()
  const toca = t >= INICIO && t < FIN
  if (toca && !fondo && !cerrado) mostrar()
  if (!toca && fondo) { fondo.remove(); fondo = null }
}

revisar()
setInterval(revisar, 1000)