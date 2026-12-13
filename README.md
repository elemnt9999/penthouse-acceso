# Penthouse · Acceso rápido + Golden Ticket

Páginas estáticas (GitHub Pages) + base de datos (Supabase). Todo gratis para arrancar.

| Archivo | Para qué |
|---|---|
| `index.html` | Invitado: pre-registro y pase con QR |
| `puerta.html` | Puerta: escanea. Solo lectura |
| `reporte.html` | Dueño: reporte por RP y correcciones |
| `rifa.html` | Dueño: sorteo y emisión del Golden Ticket |
| `oro.html` | Pase dorado del ganador |
| `config.js` | **Aquí pegas la URL y la llave de Supabase** |
| `sql/1-instalar.sql` | Crea tablas, permisos y funciones en Supabase |

## Paso 1 · Supabase (base de datos)
1. Entra a supabase.com, crea una cuenta (con el correo o GitHub **del club**, para que los datos queden en su cuenta).
2. **New project**: ponle "penthouse-acceso", escribe una contraseña de base de datos (guárdala) y elige la región más cercana. Espera un par de minutos.
3. Abre `sql/1-instalar.sql` y **cambia las dos claves**: `CAMBIA-CLAVE-PUERTA` (la usa quien escanea) y `CAMBIA-CLAVE-DUENO` (solo dueño/gerente). Claves largas, distintas entre sí.
4. En Supabase: **SQL Editor > New query**, pega todo el archivo y toca **Run**. Debe decir "Success".
5. **Project Settings > API**: copia el **Project URL** y la llave **anon / publishable**.
6. Pega esos dos datos en `config.js`.

## Paso 2 · GitHub Pages (hosting con HTTPS)
1. Crea un repositorio en GitHub (puede ser público: no hay nada secreto en los archivos; los datos y las claves viven en Supabase).
2. Sube todos estos archivos a la raíz del repositorio (**Add file > Upload files**).
3. **Settings > Pages > Build and deployment**: Source = *Deploy from a branch*, Branch = `main`, carpeta `/ (root)`. Guarda.
4. En un minuto te da la dirección: `https://TU-USUARIO.github.io/NOMBRE-DEL-REPO/`.

## Paso 3 · Prueba antes de usarlo
1. Abre `index.html`, regístrate y verifica que aparezca el pase con QR.
2. Abre `puerta.html`, entra con la clave de PUERTA y escanea ese QR: debe decir ADELANTE.
3. Escanéalo otra vez: debe decir "Ya usado".
4. Con la clave de PUERTA abre `reporte.html`: debe decir "Sin permiso".
5. Con la clave de DUEÑO en `reporte.html` debe verse tu registro. Borra las pruebas desde Supabase (Table Editor, esquema `ph`) antes del primer jueves.

## Links
- Invitados: `…/index.html` · RP: `…/index.html?rp=Nombre_Apellido` · Estand: `…/index.html?src=estand`
- Puerta: `…/puerta.html` · Reporte: `…/reporte.html` · Sorteo: `…/rifa.html`

## Cosas que debes saber
- **Permisos:** las tablas están cerradas a internet. Solo se entra por dos funciones, y la de puerta solo puede escanear y ver la lista. Cambiar una clave = volver a correr las dos líneas de `insert` del SQL.
- **Plan gratis de Supabase:** revisa en su página los límites vigentes; según recuerdo, pausa proyectos sin actividad por varios días. Antes de un jueves real, abre el panel y confirma que el proyecto esté activo. Para producción de verdad conviene el plan de pago.
- **Sin señal:** si un registro no alcanza a enviarse, se guarda en el celular y se reintenta solo al volver la conexión.
- **Respaldos:** exporta las tablas a CSV de vez en cuando (Table Editor > Export).
- **Datos personales:** el aviso de privacidad debe decir dónde se guardan los datos (Supabase). Que lo revise un abogado.
- Las claves de puerta y dueño no se guardan en los archivos: viven en la base de datos (cifradas con SHA-256).
