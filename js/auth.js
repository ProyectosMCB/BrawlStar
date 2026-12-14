import { supabase } from './supabase.js'

const $ = (id) => document.getElementById(id)
let modo = 'login'

// Si ya hay sesion, entrar directo
const { data: { session } } = await supabase.auth.getSession()
if (session) location.href = 'app.html'

function cambiarModo(nuevo) {
  modo = nuevo
  $('tab-login').classList.toggle('activo', modo === 'login')
  $('tab-registro').classList.toggle('activo', modo === 'registro')
  $('nombre').hidden = modo !== 'registro'
  $('nombre').required = modo === 'registro'
  $('enviar').textContent = modo === 'login' ? 'Entrar' : 'Crear cuenta'
  $('clave').autocomplete = modo === 'login' ? 'current-password' : 'new-password'
  $('mensaje').textContent = ''
}

$('tab-login').onclick = () => cambiarModo('login')
$('tab-registro').onclick = () => cambiarModo('registro')

$('form').addEventListener('submit', async (e) => {
  e.preventDefault()
  const email = $('email').value.trim()
  const password = $('clave').value
  $('enviar').disabled = true
  $('mensaje').textContent = 'Un momento...'

  let error, data
  if (modo === 'login') {
    ({ data, error } = await supabase.auth.signInWithPassword({ email, password }))
  } else {
    ({ data, error } = await supabase.auth.signUp({
      email, password,
      options: { data: { nombre: $('nombre').value.trim() } }
    }))
  }

  $('enviar').disabled = false
  if (error) {
    $('mensaje').textContent = error.message
    return
  }
  if (data.session) {
    location.href = 'app.html'
  } else {
    $('mensaje').textContent = 'Cuenta creada. Revisa tu correo para confirmarla y luego entra.'
  }
})
