import { supabase } from './supabase.js'
import { cargarConfig, cargarCartas, cargarJugador, cargarInventario } from './estado.js'
import { iniciarSobres } from './sobres.js'
import { iniciarPopup } from './popup.js'
import { renderAlbum } from './album.js'
import { iniciarFiguras, renderFiguras } from './figuras.js'
import { iniciarTienda, renderTienda } from './tienda.js'
import { iniciarOfertas } from './ofertas.js'
import { iniciarRuleta } from './ruleta.js'
import { iniciarAmigos } from './amigos.js'
import { iconosFijos } from './ui.js'
import { iniciarProgreso } from './progreso.js'
import { iniciarEvento } from './evento.js'
import { iniciarJuegos } from './juegos/juegos.js'
import { mostrarVista, subAlbum } from './nav.js'

const { data: { session } } = await supabase.auth.getSession()
if (!session) {
  location.href = 'index.html'
} else {
  try {
    await cargarConfig()
    await cargarCartas()
    await cargarJugador()
    await cargarInventario()
  } catch (e) {
    // Lo mas comun: el proyecto de Supabase (plan gratis) se pauso por una semana sin uso
    document.querySelector('main').innerHTML =
      '<div class="panel centro"><h2>No se pudo conectar</h2>' +
      '<p>Revisa tu internet. Si todo está bien, el proyecto de Supabase puede estar pausado: ' +
      'entra a supabase.com, abre tu proyecto y pulsa <b>Restore project</b>.</p>' +
      '<small class="nota">' + String(e.message || e).replace(/</g, '&lt;') + '</small>' +
      '<div class="botones"><button onclick="location.reload()">Reintentar</button></div></div>'
    throw e
  }

  iconosFijos()
  iniciarPopup()
  iniciarSobres()
  iniciarFiguras()
  iniciarOfertas()
  iniciarTienda()
  iniciarRuleta()
  iniciarAmigos()
  iniciarProgreso()
  iniciarEvento()
  iniciarJuegos()
  document.querySelectorAll('#subtabs-album button').forEach((b) => { b.onclick = () => subAlbum(b.dataset.sub) })
  const refrescar = () => { renderFiguras(); renderAlbum(); renderTienda() }
  refrescar()
  // cada vez que cambia algo (sobre abierto, carta pegada, compra) se redibuja todo
  document.addEventListener('inventario-cambio', refrescar)

  document.querySelectorAll('.menu button').forEach((b) => {
    b.onclick = () => mostrarVista(b.dataset.vista)
  })

  document.getElementById('salir').onclick = async () => {
    await supabase.auth.signOut()
    location.href = 'index.html'
  }
}
