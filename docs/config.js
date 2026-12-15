// Datos públicos que usan las páginas. La clave publicable no es secreta: la
// seguridad la ponen las políticas RLS y las funciones de Supabase.
window.PUESTOUCO = {
  supabaseUrl: 'https://kjygieusijqflbfmzjai.supabase.co',
  supabaseClave: 'sb_publishable_TVcnSjNzaRfNkE4wE3OylQ_poIYlIkF',
  paquete: 'es.uco.puesto_uco',
  // APK que compila GitHub Actions (.github/workflows/apk.yml) en cada cambio.
  apk: 'https://github.com/trujmedj/PuestoUCO/releases/latest/download/PuestoUCO.apk',
};

// Llamada a una función pública de Supabase (sin iniciar sesión).
window.PUESTOUCO.rpc = function (nombre, cuerpo) {
  return fetch(PUESTOUCO.supabaseUrl + '/rest/v1/rpc/' + nombre, {
    method: 'POST',
    headers: { 'apikey': PUESTOUCO.supabaseClave, 'Content-Type': 'application/json' },
    body: JSON.stringify(cuerpo || {}),
  }).then(async (r) => {
    const datos = await r.json().catch(() => null);
    if (!r.ok) throw new Error((datos && datos.message) || ('HTTP ' + r.status));
    return datos;
  });
};

// Rellena los enlaces de descarga del APK.
document.addEventListener('DOMContentLoaded', () => {
  for (const a of document.querySelectorAll('[data-apk]')) a.href = PUESTOUCO.apk;
});
